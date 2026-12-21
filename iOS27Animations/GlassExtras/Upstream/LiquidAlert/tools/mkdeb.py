#!/usr/bin/env python3
"""Cross-platform pure-Python .deb packager (avoids macOS `ar` ranlib stripping non-Mach-O members)."""

import io
import os
import stat
import sys
import tarfile
import time


def _ar_header(name: str, size: int, mtime: int) -> bytes:
    header = (
        f"{name:<16}"
        f"{mtime:<12d}"
        f"{0:<6d}"
        f"{0:<6d}"
        f"{0o100644:<8o}"
        f"{size:<10d}"
        "`\n"
    )
    raw = header.encode("ascii")
    assert len(raw) == 60, f"Invalid ar header length: {len(raw)}"
    return raw


def _make_tar_gz(root_dir: str, exclude_debian: bool) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tf:
        for dirpath, dirnames, filenames in os.walk(root_dir):
            dirnames.sort()
            filenames.sort()
            rel_dir = os.path.relpath(dirpath, root_dir)
            if exclude_debian and (rel_dir == "DEBIAN" or rel_dir.startswith("DEBIAN" + os.sep)):
                continue
            if rel_dir != ".":
                arc = "./" + rel_dir.replace(os.sep, "/")
                ti = tf.gettarinfo(dirpath, arcname=arc)
                ti.uid = 0
                ti.gid = 0
                ti.uname = "root"
                ti.gname = "wheel"
                tf.addfile(ti)
            for fn in filenames:
                full = os.path.join(dirpath, fn)
                rel = os.path.relpath(full, root_dir)
                if exclude_debian and (rel == "DEBIAN" or rel.startswith("DEBIAN" + os.sep)):
                    continue
                arc = "./" + rel.replace(os.sep, "/")
                ti = tf.gettarinfo(full, arcname=arc)
                ti.uid = 0
                ti.gid = 0
                ti.uname = "root"
                ti.gname = "wheel"
                if stat.S_ISLNK(os.lstat(full).st_mode):
                    tf.addfile(ti)
                else:
                    with open(full, "rb") as fp:
                        tf.addfile(ti, fp)
    return buf.getvalue()


def build_deb(stage_dir: str, out_path: str) -> None:
    debian_dir = os.path.join(stage_dir, "DEBIAN")
    if not os.path.isdir(debian_dir):
        raise FileNotFoundError(f"Missing DEBIAN directory in {stage_dir}")

    mtime = int(time.time())
    debian_binary = b"2.0\n"
    control_tar = _make_tar_gz(debian_dir, exclude_debian=False)
    data_tar = _make_tar_gz(stage_dir, exclude_debian=True)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as out:
        out.write(b"!<arch>\n")
        for member_name, payload in (
            ("debian-binary", debian_binary),
            ("control.tar.gz", control_tar),
            ("data.tar.gz", data_tar),
        ):
            out.write(_ar_header(member_name, len(payload), mtime))
            out.write(payload)
            if len(payload) % 2 == 1:
                out.write(b"\n")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <stage_dir> <out.deb>", file=sys.stderr)
        sys.exit(2)
    build_deb(sys.argv[1], sys.argv[2])
