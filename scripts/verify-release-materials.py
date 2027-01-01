#!/usr/bin/env python3
"""Verify release source archive materials against the exact packaged closure, copy notices."""
import argparse, hashlib, json, re, shutil, tarfile
from pathlib import Path

def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def read(path):return json.loads(path.read_text())
def fail(msg):raise SystemExit(msg)
def verify(materials,packaged,output,version):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",version):fail("Invalid release version")
    rows=read(packaged/"native-provenance.json")["libraries"]
    previous=read(materials/"native-provenance.json")["libraries"]
    signature=lambda rows: sorted((x["formula"],x["formula_version"],x["dylib"],x["input_sha256"]) for x in rows)
    if signature(rows)!=signature(previous):fail("Source materials do not match exact input binaries")
    expected={(x["formula"],x["formula_version"]) for x in rows}
    formulas=read(materials/"formulas.json")
    if expected!={(x["name"],x["version"]) for x in formulas}:fail("Incomplete formula closure")
    sources=read(materials/"sources.json")
    if {x["formula"] for x in sources if x["role"]=="primary"}!={x[0] for x in expected}:fail("Missing primary sources")
    for x in sources:
        path=materials/x["file"]
        if not path.is_file() or digest(path)!=x["sha256_actual"]:fail("Source material hash mismatch: "+x["file"])
        if x["sha256_expected"]:
            if x["sha256_actual"]!=x["sha256_expected"]:fail("Formula checksum mismatch")
        elif x["status"]=="pinned_git_archive":
            if not re.fullmatch(r"[a-f0-9]{40}",x["git_revision"]):fail("Unpinned archive")
            with tarfile.open(path) as t:
                if x["git_revision"] not in t.next().name:fail("Git archive does not identify expected revision")
        elif x["status"]!="exact_formula_commit_patch" or not re.fullmatch(r"[a-f0-9]{40}",x["git_revision"]):fail("Unverified source or patch")
    output.mkdir(parents=True,exist_ok=True)
    for f in formulas:
        name=f["name"];folder=materials/name;dst=output/name;dst.mkdir(exist_ok=True)
        recipe=folder/(name+".rb")
        if not recipe.is_file():fail("Missing recipe "+name)
        shutil.copyfile(recipe,dst/recipe.name)
        count=0
        for notice in f["notice_files"]:
            shutil.copyfile(folder/notice,dst/notice);count+=1
        upstream=folder/"upstream-notices"
        if upstream.is_dir():
            shutil.copytree(upstream,dst/"upstream-notices",dirs_exist_ok=True)
            count+=sum(x.is_file() for x in upstream.rglob("*"))
        if not count:fail("Missing notices "+name)
    for f in ("HOMEBREW-CORE-LICENSE.txt","formulas.json","sources.json"):
        shutil.copyfile(materials/f,output/f)
    shutil.copyfile(packaged/"native-provenance.json",output/"native-provenance.json")
    (output/"CORRESPONDING-SOURCE.txt").write_text(
        f"VION Native {version}, GPL-3.0-or-later.\n"
        "App source, complete native dependency source materials, patches, exact installed Homebrew build recipes, "
        "notices and source hashes are available free of charge with the same release:\n"
        f"https://github.com/Michael09011/VION-Native/releases/tag/v{version}\n"
        f"Native source archive: VION-Native-{version}-native-sources.tar.gz\n"
        "The libraries are dynamically linked. See the release source archive and LICENSING.md for rebuild/relink instructions.\n")
    print(f"Verified {len(rows)} bundled libraries, {len(formulas)} formulae, {len(sources)} source/patch artifacts")

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("materials",type=Path);p.add_argument("packaged",type=Path);p.add_argument("output",type=Path)
    p.add_argument("--release-version",required=True)
    a=p.parse_args();verify(a.materials,a.packaged,a.output,a.release_version)
