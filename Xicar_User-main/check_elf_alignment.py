#!/usr/bin/env python3
"""
Check ELF alignment for 16KB page size support.
Verifies that all shared libraries (.so files) in an APK/AAB have
their LOAD segments aligned to 16KB (0x4000) boundaries.
"""

import sys
import os
import zipfile
import struct
import tempfile
import shutil

def check_elf_alignment(filepath):
    """Check if an ELF file has 16KB-aligned LOAD segments."""
    with open(filepath, 'rb') as f:
        magic = f.read(4)
        if magic != b'\x7fELF':
            return None, "Not an ELF file"
        
        ei_class = struct.unpack('B', f.read(1))[0]
        is_64bit = (ei_class == 2)
        
        f.seek(0)
        if is_64bit:
            f.seek(32)
            e_phoff = struct.unpack('<Q', f.read(8))[0]
            f.seek(54)
            e_phentsize = struct.unpack('<H', f.read(2))[0]
            e_phnum = struct.unpack('<H', f.read(2))[0]
        else:
            f.seek(28)
            e_phoff = struct.unpack('<I', f.read(4))[0]
            f.seek(42)
            e_phentsize = struct.unpack('<H', f.read(2))[0]
            e_phnum = struct.unpack('<H', f.read(2))[0]
        
        max_align = 0
        for i in range(e_phnum):
            f.seek(e_phoff + i * e_phentsize)
            if is_64bit:
                p_type = struct.unpack('<I', f.read(4))[0]
                f.read(4)  # p_flags
                f.read(8)  # p_offset
                f.read(8)  # p_vaddr
                f.read(8)  # p_paddr
                f.read(8)  # p_filesz
                f.read(8)  # p_memsz
                p_align = struct.unpack('<Q', f.read(8))[0]
            else:
                p_type = struct.unpack('<I', f.read(4))[0]
                f.read(4)  # p_offset
                f.read(4)  # p_vaddr
                f.read(4)  # p_paddr
                f.read(4)  # p_filesz
                f.read(4)  # p_memsz
                f.read(4)  # p_flags
                p_align = struct.unpack('<I', f.read(4))[0]
            
            if p_type == 1:  # PT_LOAD
                if p_align > max_align:
                    max_align = p_align
        
        return max_align, None

def check_archive(archive_path):
    print(f"\n🔍 Checking: {os.path.basename(archive_path)}\n")
    
    tmpdir = tempfile.mkdtemp()
    issues = []
    checked = 0
    passed = 0
    
    try:
        with zipfile.ZipFile(archive_path, 'r') as zf:
            so_files = [n for n in zf.namelist() if n.endswith('.so')]
            
            if not so_files:
                print("⚠️  No .so files found in archive")
                return
            
            for so_name in sorted(so_files):
                extracted = zf.extract(so_name, tmpdir)
                max_align, error = check_elf_alignment(extracted)
                
                if error:
                    continue
                
                checked += 1
                is_16kb = max_align >= 0x4000
                
                short_name = so_name.split('/')[-1]
                arch = ""
                if 'arm64' in so_name or 'aarch64' in so_name:
                    arch = "arm64"
                elif 'armeabi' in so_name:
                    arch = "arm32"
                elif 'x86_64' in so_name:
                    arch = "x86_64"
                elif 'x86' in so_name:
                    arch = "x86"
                
                align_str = f"{max_align:#x}" if max_align else "0x0"
                status = "✅" if is_16kb else "❌"
                
                if is_16kb:
                    passed += 1
                else:
                    issues.append(f"  {short_name} ({arch}) - alignment: {align_str}")
                
                print(f"  {status} {short_name:40s} [{arch:5s}] align={align_str}")
        
        print(f"\n{'='*60}")
        print(f"  Checked: {checked} shared libraries")
        print(f"  Passed:  {passed}/{checked}")
        
        if issues:
            print(f"\n  ❌ NOT 16KB COMPATIBLE - {len(issues)} libraries need fixing:")
            for issue in issues:
                print(issue)
        else:
            print(f"\n  ✅ ALL LIBRARIES ARE 16KB PAGE SIZE COMPATIBLE!")
        print(f"{'='*60}\n")
        
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(f"Usage: python3 {sys.argv[0]} <path-to-apk-or-aab>")
        sys.exit(1)
    
    path = sys.argv[1]
    if not os.path.exists(path):
        print(f"❌ File not found: {path}")
        sys.exit(1)
    
    check_archive(path)
