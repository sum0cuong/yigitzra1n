#!/usr/bin/env python3
"""Validate staged iPhone Carrier Bundles and CountryBundles trees deterministically."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import posixpath
import sys
from pathlib import Path
from typing import Any

CARRIER_TREES = (
    "System/Library/Carrier Bundles/iPhone",
    "System/Library/CountryBundles/iPhone",
)


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _resolve_virtual_path(vroot: Path, start_rel: str, *, max_hops: int = 32) -> tuple[str | None, str | None]:
    """Resolve a path strictly inside vroot, following symlinks step-by-step.

    Returns (resolved_rel_posix, error_reason).
    """
    raw_parts = [p for p in start_rel.lstrip("/").split("/") if p]
    if not raw_parts:
        return "", None

    visited_links: set[str] = set()
    hops = 0
    parts = raw_parts
    built = ""
    i = 0
    while i < len(parts):
        part = parts[i]
        i += 1
        if part in ("", "."):
            continue
        if part == "..":
            if not built:
                return None, f"escapes virtual root via '..': {start_rel}"
            if built:
                cur_dir = vroot / built
                if not cur_dir.is_dir():
                    return None, f"missing or non-directory intermediate path {built}"
            built = posixpath.dirname(built)
            if built == ".":
                built = ""
            continue
        cand = f"{built}/{part}" if built else part
        p = vroot / cand
        if p.is_symlink():
            if cand in visited_links:
                return None, f"symlink cycle at {cand}"
            hops += 1
            if hops > max_hops:
                return None, f"too many symlink hops resolving {start_rel}"
            visited_links.add(cand)
            tgt = os.readlink(p)
            if tgt.startswith("/"):
                next_parts = [x for x in tgt.lstrip("/").split("/") if x]
                built = ""
            else:
                next_parts = [x for x in tgt.split("/") if x]
            parts = next_parts + parts[i:]
            i = 0
            continue
        built = cand

    target = vroot / built if built else vroot
    if not target.exists():
        return None, f"missing target {built or '/'}"
    return built, None


def _scan_tree(tree_root: Path, errors: list[str], label: str) -> tuple[dict[str, str], dict[str, str], list[str], list[str]]:
    """Return (files_sha256, symlinks_target, bundles, n_series_overrides)."""
    files: dict[str, str] = {}
    symlinks: dict[str, str] = {}
    bundles: list[str] = []
    n_overrides: list[str] = []

    def _on_walk_error(exc: OSError) -> None:
        errors.append(f"{label}: traversal error: {exc}")

    for cur_dir, dirnames, filenames in os.walk(tree_root, followlinks=False, onerror=_on_walk_error):
        cur_p = Path(cur_dir)
        kept_dirs: list[str] = []
        for d in sorted(dirnames):
            dp = cur_p / d
            rel = dp.relative_to(tree_root).as_posix()
            if dp.is_symlink():
                symlinks[rel] = os.readlink(dp)
                if cur_p == tree_root and d.endswith(".bundle"):
                    bundles.append(d)
            else:
                if cur_p == tree_root and d.endswith(".bundle"):
                    bundles.append(d)
                kept_dirs.append(d)
        dirnames[:] = kept_dirs

        for fn in sorted(filenames):
            fp = cur_p / fn
            rel = fp.relative_to(tree_root).as_posix()
            low = fn.lower()
            if low.startswith(("overrides_n66", "overrides_n71")):
                n_overrides.append(rel)
            if fp.is_symlink():
                symlinks[rel] = os.readlink(fp)
                if cur_p == tree_root and fn.endswith(".bundle"):
                    bundles.append(fn)
            elif fp.is_file():
                files[rel] = _sha256_file(fp)

    return files, symlinks, sorted(bundles), sorted(n_overrides)


def _collect_der_pri_names(obj: Any, out: set[str]) -> None:
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == "DerPriFileName" and isinstance(v, str) and v.strip():
                out.add(v.strip())
            else:
                _collect_der_pri_names(v, out)
    elif isinstance(obj, list):
        for item in obj:
            _collect_der_pri_names(item, out)


def validate_carrier_trees(
    target_root: Path,
    donor_root: Path | None = None,
    *,
    check_pri: bool = True,
) -> dict[str, Any]:
    errors: list[str] = []
    warnings: list[str] = []
    summary_trees: dict[str, Any] = {}

    for rel_tree in CARRIER_TREES:
        t_dir = target_root / rel_tree
        if t_dir.is_symlink():
            errors.append(f"{rel_tree} is a symlink (-> {os.readlink(t_dir)}), expected real directory")
            continue
        if not t_dir.is_dir():
            errors.append(f"{rel_tree} is missing or not a directory in target")
            continue

        t_files, t_links, t_bundles, t_n_ovr = _scan_tree(t_dir, errors, rel_tree)
        d_files: dict[str, str] | None = None
        d_links: dict[str, str] | None = None
        if donor_root is not None:
            d_dir = donor_root / rel_tree
            if d_dir.is_symlink() or not d_dir.is_dir():
                errors.append(f"{rel_tree} is missing or symlink in donor root")
            else:
                d_files, d_links, _, _ = _scan_tree(d_dir, errors, f"donor:{rel_tree}")
                missing_files = sorted(set(d_files) - set(t_files))
                extra_files = sorted(set(t_files) - set(d_files))
                hash_mismatches = sorted(
                    k for k in (set(d_files) & set(t_files)) if d_files[k] != t_files[k]
                )
                missing_links = sorted(set(d_links) - set(t_links))
                extra_links = sorted(set(t_links) - set(d_links))
                target_mismatches = sorted(
                    k for k in (set(d_links) & set(t_links)) if d_links[k] != t_links[k]
                )
                if missing_files:
                    errors.append(f"{rel_tree}: {len(missing_files)} missing file(s), e.g. {missing_files[:3]}")
                if extra_files:
                    errors.append(f"{rel_tree}: {len(extra_files)} unexpected extra file(s), e.g. {extra_files[:3]}")
                if hash_mismatches:
                    errors.append(f"{rel_tree}: {len(hash_mismatches)} file hash mismatch(es), e.g. {hash_mismatches[:3]}")
                if missing_links:
                    errors.append(f"{rel_tree}: {len(missing_links)} missing symlink(s), e.g. {missing_links[:3]}")
                if extra_links:
                    errors.append(f"{rel_tree}: {len(extra_links)} unexpected extra symlink(s), e.g. {extra_links[:3]}")
                if target_mismatches:
                    errors.append(
                        f"{rel_tree}: {len(target_mismatches)} symlink target mismatch(es), e.g. {target_mismatches[:3]}"
                    )

        # Resolve every symlink strictly inside target_root (detects cycles, escapes, dangling chains).
        link_problems: list[str] = []
        fatal_link_problems: list[str] = []
        for lrel, ltarget in t_links.items():
            resolved_rel, reason = _resolve_virtual_path(target_root, f"{rel_tree}/{lrel}")
            if reason is not None or resolved_rel is None:
                entry = f"{lrel} -> {ltarget} ({reason})"
                if reason and ("cycle" in reason or "escapes virtual root" in reason or "too many symlink hops" in reason):
                    fatal_link_problems.append(entry)
                else:
                    link_problems.append(entry)
        if fatal_link_problems:
            errors.append(f"{rel_tree}: {len(fatal_link_problems)} invalid symlink(s), e.g. {fatal_link_problems[:3]}")
        if link_problems:
            if d_links is not None and donor_root is not None:
                donor_problems: set[str] = set()
                for dlrel, dltarget in d_links.items():
                    dres, dreason = _resolve_virtual_path(donor_root, f"{rel_tree}/{dlrel}")
                    if dreason is not None or dres is None:
                        donor_problems.add(f"{dlrel} -> {dltarget} ({dreason})")
                new_problems = [x for x in link_problems if x not in donor_problems]
                if new_problems:
                    errors.append(f"{rel_tree}: {len(new_problems)} broken/invalid symlink(s), e.g. {new_problems[:3]}")
                elif link_problems:
                    warnings.append(f"{rel_tree}: {len(link_problems)} stock donor broken symlink(s)")
            else:
                errors.append(f"{rel_tree}: {len(link_problems)} broken/invalid symlink(s), e.g. {link_problems[:3]}")

        # Validate each distinct resolved bundle directory once (covers symlinked .bundle entries).
        missing_pri: list[str] = []
        corrupt_plists: list[str] = []
        missing_sigs: list[str] = []
        validated_real_bundles: set[str] = set()
        for bname in t_bundles:
            resolved_rel, reason = _resolve_virtual_path(target_root, f"{rel_tree}/{bname}")
            if reason is not None or resolved_rel is None:
                continue
            if resolved_rel in validated_real_bundles:
                continue
            bdir = target_root / resolved_rel
            if not bdir.is_dir():
                errors.append(f"{rel_tree}/{bname}: resolved target is not a directory ({resolved_rel})")
                continue
            validated_real_bundles.add(resolved_rel)

            for fn in sorted(os.listdir(bdir)):
                if fn != "carrier.plist" and not (fn.startswith("overrides_") and fn.endswith(".plist")):
                    continue
                fp_rel, fp_reason = _resolve_virtual_path(target_root, f"{resolved_rel}/{fn}")
                if fp_reason is not None or fp_rel is None:
                    corrupt_plists.append(f"{bname}/{fn}: {fp_reason}")
                    continue
                fp = target_root / fp_rel
                if not fp.is_file():
                    corrupt_plists.append(f"{bname}/{fn}: not a regular file")
                    continue
                try:
                    data = plistlib.loads(fp.read_bytes())
                except Exception as exc:
                    corrupt_plists.append(f"{bname}/{fn}: {exc}")
                    continue
                if check_pri:
                    pri_names: set[str] = set()
                    _collect_der_pri_names(data, pri_names)
                    for pri in sorted(pri_names):
                        pri_rel, pri_reason = _resolve_virtual_path(target_root, f"{resolved_rel}/{pri}")
                        if pri_reason is not None or pri_rel is None or not (target_root / pri_rel).is_file():
                            detail = pri_reason or "not a regular file"
                            missing_pri.append(f"{bname}/{fn} -> {pri} ({detail})")
                if fn.startswith("overrides_") and fn.endswith(".plist"):
                    sig_rel, sig_reason = _resolve_virtual_path(target_root, f"{resolved_rel}/signatures/{fn}")
                    if sig_reason is not None or sig_rel is None or not (target_root / sig_rel).is_file():
                        missing_sigs.append(f"{bname}/signatures/{fn}")

        if corrupt_plists:
            errors.append(f"{rel_tree}: {len(corrupt_plists)} corrupt plist(s), e.g. {corrupt_plists[:3]}")
        if missing_pri:
            errors.append(f"{rel_tree}: {len(missing_pri)} missing/invalid DerPriFileName target(s), e.g. {missing_pri[:3]}")
        if missing_sigs:
            warnings.append(f"{rel_tree}: {len(missing_sigs)} override(s) without signature plist, e.g. {missing_sigs[:3]}")

        summary_trees[rel_tree] = {
            "files": len(t_files),
            "symlinks": len(t_links),
            "bundles": len(validated_real_bundles),
            "n_series_overrides": len(t_n_ovr),
            "n_series_override_sample": t_n_ovr[:5],
            "missing_sigs": len(missing_sigs),
        }

    return {
        "ok": not errors,
        "trees": summary_trees,
        "errors": errors,
        "warnings": warnings,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Validate staged Carrier Bundles and CountryBundles trees")
    ap.add_argument("--target-root", required=True, help="RootFS directory containing System/Library/Carrier Bundles/iPhone")
    ap.add_argument("--donor-root", help="Optional stock iPhone 8 16.7.16 donor RootFS to compare hashes/symlinks")
    ap.add_argument("--no-pri-check", action="store_true", help="Skip DerPriFileName target existence check")
    ap.add_argument("--json", action="store_true", help="Emit JSON summary")
    args = ap.parse_args(argv)

    result = validate_carrier_trees(
        Path(args.target_root),
        Path(args.donor_root) if args.donor_root else None,
        check_pri=not args.no_pri_check,
    )
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        for rel_tree, info in result["trees"].items():
            print(
                f"  [*] {rel_tree}: {info['files']} file(s), {info['symlinks']} symlink(s), "
                f"{info['bundles']} bundle(s), {info['n_series_overrides']} N66/N71 override(s)"
            )
        for w in result["warnings"]:
            print(f"  [!] WARN: {w}", file=sys.stderr)
        for e in result["errors"]:
            print(f"  [!] ERROR: {e}", file=sys.stderr)
        if result["ok"]:
            print("  [+] Carrier Bundle validation passed.")
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
