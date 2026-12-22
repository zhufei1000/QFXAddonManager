"""Rebuild the in-game ranked Summary catalog from versioned, offline inputs."""
import argparse
import csv
import re
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "QFXAddonManager_Config"
DESTINATION = CONFIG / "UI/CurseForgeRankedSummaries.lua"
LANGUAGES = ("enUS", "zhCN", "zhTW")


def read_tsv(path):
    with path.open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream, delimiter="\t", quoting=csv.QUOTE_NONE))


def read_summaries(targets, curated):
    path = ROOT / "data/cf_ranked_summaries.tsv"
    summaries = {}
    for row in read_tsv(path):
        project_id = int(row["project_id"])
        if project_id in summaries or project_id in curated or targets.get(project_id) != row["slug"]:
            raise ValueError(f"Duplicate or mismatched project: {project_id} / {row['slug']}")
        texts = tuple(row[locale] for locale in LANGUAGES)
        if None in row or any(not text or text != text.strip() or re.search(r"[\x00-\x1f\x7f\ufffd]", text)
                              for text in texts):
            raise ValueError(f"Missing or malformed Summary: {project_id}")
        summaries[project_id] = texts
    missing = targets.keys() - curated - summaries.keys()
    if missing:
        raise ValueError(f"Missing localized projects: {', '.join(map(str, sorted(missing)))}")
    return summaries


def read_folders(manifest, edition):
    path = CONFIG / f"Integration/Ranked/{edition.title()}.lua"
    names = {line.partition("\t")[0] for line in path.read_text(encoding="utf-8").splitlines() if "\t" in line}
    owners = defaultdict(set)
    for row in manifest:
        if row["client"] == edition:
            for folder in (row.get("root_folders") or "").split("; "):
                if folder.lower() in names:
                    owners[folder.lower()].add(int(row["project_id"]))
    if names - owners.keys():
        raise ValueError(f"Folders without verified owners in {edition}: {sorted(names - owners.keys())}")
    return owners


def pack(rows):
    contents = "\n".join(rows) + "\n"
    if "]====]" in contents:
        raise ValueError("Catalog contains its Lua long-string delimiter")
    return "[====[\n" + contents + "]====]"


def build():
    manifest = read_tsv(ROOT / "tests/fixtures/cf_ranked_projects.tsv")
    manifest.extend(read_tsv(ROOT / "tests/fixtures/cf_ranked_delta.tsv"))
    # A renamed project may join the other client under a different slug.
    targets = {}
    for row in manifest:
        if row["status"] != "support":
            targets.setdefault(int(row["project_id"]), row["slug"])
    curated_source = (CONFIG / "UI/CurseForgeSummaries.lua").read_text(encoding="utf-8")
    curated = {int(value) for value in re.findall(r"^\s*\[(\d+)\] = \{", curated_source, re.M)}
    summaries = read_summaries(targets, curated)
    retail, forever = (read_folders(manifest, edition) for edition in ("retail", "forever"))
    all_owners = defaultdict(set)
    for catalog in (retail, forever):
        for name, ids in catalog.items():
            all_owners[name].update(ids)
    if targets.keys() - set().union(*all_owners.values()):
        raise ValueError("A ranked project has no reachable folder")
    for name, project_id in re.findall(r'^\s*\["([^"]+)"\] = (\d+),$', curated_source, re.M):
        if name in all_owners:
            all_owners[name].add(int(project_id))

    def map_rows(catalog):
        for name, ids in sorted(catalog.items()):
            flag = "!" if len(all_owners[name]) > 1 else ""
            yield f"{name}\t{flag}{','.join(map(str, sorted(ids)))}"

    summary_rows = ("\t".join((str(project_id), *texts)) for project_id, texts in sorted(summaries.items()))
    prefix = """-- Generated offline by tools/build_cf_ranked_summaries.py.
-- Project IDs and folder candidates come from cf_ranked_projects.tsv and cf_ranked_delta.tsv in tests/fixtures.
-- The numbered rows contain verified project Summaries, not project descriptions.
-- Keep the folder maps client-specific and confirm any shared names by project ID.
local UI = _G.QFXAddonManager.UI
UI.SetCurseForgeRankedSummaries("""
    payload = prefix + ",\n".join(map(pack, (summary_rows, map_rows(retail), map_rows(forever)))) + ")\n"
    return payload.encode("utf-8"), len(targets), len(summaries)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="Regenerate the Lua catalog instead of checking it")
    args = parser.parse_args()
    payload, total, packed = build()
    if args.write:
        DESTINATION.write_bytes(payload)
    elif not DESTINATION.is_file() or DESTINATION.read_bytes() != payload:
        parser.exit(1, "Ranked Summary data is out of date: run python tools/build_cf_ranked_summaries.py --write\n")
    print(f"Ranked Summary catalog: {total} projects, {packed} generated trilingual rows; offline output verified")


if __name__ == "__main__":
    main()
