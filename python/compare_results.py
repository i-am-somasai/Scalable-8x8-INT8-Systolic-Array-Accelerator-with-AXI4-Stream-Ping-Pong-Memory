import argparse
import sys
import os

def read_hex(filename, pack_width):
    lines = []
    with open(filename, "r") as f:
        for line in f:
            line = line.strip()
            if not line: continue
            chars_per_elem = pack_width // 4
            num_elems = len(line) // chars_per_elem
            row = []
            for i in range(num_elems):
                idx = len(line) - (i + 1) * chars_per_elem
                val_hex = line[idx : idx + chars_per_elem]
                val = int(val_hex, 16)
                if pack_width == 32:
                    if val >= (1 << 31):
                        val -= (1 << 32)
                elif pack_width == 8:
                    if val >= (1 << 7):
                        val -= (1 << 8)
                row.append(val)
            lines.append(row)
    return lines

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--exp", default="verification/test_vectors/C_exp.hex")
    parser.add_argument("--rtl", default="verification/test_vectors/C_rtl.hex")
    parser.add_argument("--pack-width", type=int, default=32, choices=[8, 32])
    args = parser.parse_args()

    if not os.path.exists(args.rtl):
        print(f"ERROR: {args.rtl} not found.")
        sys.exit(1)

    exp = read_hex(args.exp, args.pack_width)
    rtl = read_hex(args.rtl, args.pack_width)
    
    if len(exp) != len(rtl):
        print(f"ERROR: Row count mismatch. Expected {len(exp)}, got {len(rtl)}")
        sys.exit(1)
        
    mismatches = 0
    for i, (e_row, r_row) in enumerate(zip(exp, rtl)):
        if e_row != r_row:
            print(f"Mismatch at row {i}:")
            print(f"  Exp: {e_row}")
            print(f"  RTL: {r_row}")
            mismatches += 1
            
    if mismatches > 0:
        print(f"TEST FAILED with {mismatches} mismatches.")
        sys.exit(1)
    else:
        print("TEST PASSED: RTL matches Golden Model perfectly.")
        sys.exit(0)
