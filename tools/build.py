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


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    mode=parser.parse_args()
    desc=ET.parse(base/"modDesc.xml")
    require(desc.find("multiplayer").get("supported")=="true","Multiplayer flag")
    require(desc.find("dependencies") is None,"Unexpected dependency")
    bindings={a.get("action") for a in desc.findall("inputBinding/actionBinding")}
    require(bindings=={a.get("name") for a in desc.findall("actions/action")},"Bindings")
    languages=[]
    keys=None
    for lang in ("en","de","fr","ru","uk"):
        filename=desc.find("l10n").get("filenamePrefix")+"_"+lang+".xml"
        languages.append(filename)
        labels={t.get("name") for t in ET.parse(base/filename).findall("texts/text") if t.get("text")}
        require({"input_"+x for x in bindings}<=labels,"Bindings in "+lang)
        require(keys is None or keys==labels,"Missing labels in "+lang)
        keys=labels
    ET.parse(base/"gui/Areas.xml")
    scripts=[s.get("filename") for s in desc.findall("extraSourceFiles/sourceFile")]
    require(set(scripts)=={p.relative_to(base).as_posix() for p in (base/"scripts").glob("*.lua")},"Source list")
    names=["modDesc.xml",desc.findtext("iconFilename"),"gui/Areas.xml","gui/pixel.dds",*languages,*scripts]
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
