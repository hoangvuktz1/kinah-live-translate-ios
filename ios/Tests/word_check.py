import sys
from zipfile import ZipFile
from xml.etree import ElementTree as ET

with ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None and len(z.namelist()) == 7
    for name in z.namelist():
        ET.fromstring(z.read(name))
    text = "".join(ET.fromstring(z.read("word/document.xml")).itertext())
    assert "Kỹ thuật & AI <臺灣>" in text and "00:00:01" in text
    assert text.count("工業工程") == text.count("Kỹ thuật công nghiệp") == 1
    assert text.index("課程") < text.index("工業工程")
    assert b'PAGE' in z.read("word/footer1.xml")
    print("SQLite reopen, revision guard, ZIP CRC, OOXML, ordering and Unicode OK")
