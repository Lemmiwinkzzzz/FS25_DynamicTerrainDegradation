"""Package the standalone FS25 mod. Run with --check to verify the existing ZIP."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from xml.etree import ElementTree as ET
import argparse
import struct

base=Path(__file__).resolve().parents[1]
target=base/"FS25_DynamicTerrainDegradation.zip"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def check_description(readme, description):
    start, end = "<!-- mod-description:start -->", "<!-- mod-description:end -->"
    require(readme.count(start) == readme.count(end) == 1,
            "Mark the mod description once in README.md")
    body, closing, _ = readme.partition(start)[2].partition(end)
    require(closing and body.strip(),
            "Check the description markers in README.md")
    # GitHub displays a heading and bold feature names. FS25 uses plain text.
    plain = body.strip().replace("## Features", "Features").replace("**", "")
    require(plain == (description or "").strip(),
            "Review and update the overview and features in README.md and modDesc.xml together")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    mode=parser.parse_args()
    desc=ET.parse(base/"modDesc.xml")
    check_description((base/"README.md").read_text(encoding="utf-8"),desc.findtext("description/en"))
    require(desc.find("multiplayer").get("supported")=="true","Multiplayer flag")
    require(desc.find("dependencies") is None,"Unexpected dependency")
    require(all(desc.find(key) is None for key in ("actions","inputBinding","l10n")),"Unexpected controls or labels")
    scripts=[s.get("filename") for s in desc.findall("extraSourceFiles/sourceFile")]
    require(set(scripts)=={p.relative_to(base).as_posix() for p in (base/"scripts").glob("*.lua")},"Source list")
    names=["modDesc.xml",desc.findtext("iconFilename"),*scripts]
    files={n:(base/n).read_bytes() for n in names}
    icon=files["icon.dds"]
    require(icon[:4]==b"DDS " and struct.unpack_from("<II",icon,12)==(512,512),"Icon")
    if not mode.check:
        with ZipFile(target,"w") as z:
            for name,data in files.items():
                entry=ZipInfo(name,(2025,1,1,0,0,0))
                entry.create_system=3
                entry.external_attr=0o100644 << 16
                z.writestr(entry,data,ZIP_DEFLATED,compresslevel=9)
    with ZipFile(target) as z:
        require(z.namelist()==names,"ZIP layout")
        for n,data in files.items():
            require(z.read(n)==data,"Rebuild ZIP for "+n)
    print(target.name,desc.findtext("version"),sha256(target.read_bytes()).hexdigest())


if __name__=="__main__":
    main()
