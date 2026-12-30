import argparse
import os
import random

from golden_model import HAS_NUMPY, compute_systolic_matmul, np, requantize_matrix


def _rand_matrix(rows, cols, rng):
    if HAS_NUMPY:
        return rng.integers(-128, 128, size=(rows, cols), dtype=np.int8)
    return [[rng.randint(-128, 127) for _ in range(cols)] for _ in range(rows)]


def _const_matrix(rows, cols, val):
    if HAS_NUMPY:
        return np.full((rows, cols), val, dtype=np.int8)
    return [[val for _ in range(cols)] for _ in range(rows)]


def _transpose(mat):
    if HAS_NUMPY:
        return mat.T
    rows = len(mat)
    cols = len(mat[0])
    return [[mat[r][c] for r in range(rows)] for c in range(cols)]


def _flip_rows(mat):
    if HAS_NUMPY:
        return np.flipud(mat)
    return list(reversed(mat))


def _slice_tile_a(A, k_idx, dim):
    if HAS_NUMPY:
        return A[:, k_idx * dim : (k_idx + 1) * dim]
    return [row[k_idx * dim : (k_idx + 1) * dim] for row in A]


def _slice_tile_b(B, k_idx, dim):
    if HAS_NUMPY:
        return B[k_idx * dim : (k_idx + 1) * dim, :]
    return B[k_idx * dim : (k_idx + 1) * dim]


def write_hex(filename, matrices, pack_width):
    with open(filename, "w") as f:
        for m in matrices:
            for row in m:
                row_hex = ""
                for val in reversed(row):
                    v = int(val)
                    if pack_width == 8:
                        row_hex += f"{v & 0xFF:02x}"
                    elif pack_width == 32:
                        row_hex += f"{v & 0xFFFFFFFF:08x}"
                f.write(f"{row_hex}\n")


def generate_vectors(
    num_random=1000,
    array_dim=8,
    seed=42,
    out_dir="verification/test_vectors",
    requant_en=False,
    requant_shift=0,
    relu_en=False,
):
    os.makedirs(out_dir, exist_ok=True)
    if HAS_NUMPY:
        rng = np.random.default_rng(seed)
    else:
        rng = random.Random(seed)
    py_rng = random.Random(seed)

    A_list, B_list, C_list, K_tiles_list = [], [], [], []

    # Directed edge / corner cases (8 transactions, K in 1..4)
    directed = [
        (1, _rand_matrix(array_dim, array_dim, rng), _rand_matrix(array_dim, array_dim, rng)),
        (2, _rand_matrix(array_dim, 2 * array_dim, rng), _rand_matrix(2 * array_dim, array_dim, rng)),
        (3, _rand_matrix(array_dim, 3 * array_dim, rng), _rand_matrix(3 * array_dim, array_dim, rng)),
        (4, _rand_matrix(array_dim, 4 * array_dim, rng), _rand_matrix(4 * array_dim, array_dim, rng)),
        (2, _const_matrix(array_dim, 2 * array_dim, 127), _const_matrix(2 * array_dim, array_dim, -128)),
        (2, _const_matrix(array_dim, 2 * array_dim, -128), _const_matrix(2 * array_dim, array_dim, -128)),
        (2, _const_matrix(array_dim, 2 * array_dim, 0), _rand_matrix(2 * array_dim, array_dim, rng)),
        (1, _const_matrix(array_dim, array_dim, 127), _const_matrix(array_dim, array_dim, 127)),
    ]

    for k_tiles, A, B in directed:
        A_list.append(A)
        B_list.append(B)
        C_list.append(compute_systolic_matmul(A, B))
        K_tiles_list.append(k_tiles)

    # Randomized multi-K transactions (K in 1..4)
    for _ in range(num_random):
        k_tiles = py_rng.randint(1, 4)
        k_dim = k_tiles * array_dim
        A = _rand_matrix(array_dim, k_dim, rng)
        B = _rand_matrix(k_dim, array_dim, rng)
        A_list.append(A)
        B_list.append(B)
        C_list.append(compute_systolic_matmul(A, B))
        K_tiles_list.append(k_tiles)

    A_tiles_flat = []
    B_tiles_flat = []
    for A, B, k_tiles in zip(A_list, B_list, K_tiles_list):
        for k in range(k_tiles):
            A_tile = _slice_tile_a(A, k, array_dim)
            B_tile = _slice_tile_b(B, k, array_dim)
            A_tiles_flat.append(_transpose(A_tile))
            B_tiles_flat.append(B_tile)

    write_hex(os.path.join(out_dir, "A.hex"), A_tiles_flat, pack_width=8)
    write_hex(os.path.join(out_dir, "B.hex"), B_tiles_flat, pack_width=8)
    if requant_en:
        C_out = [requantize_matrix(C, shift=requant_shift, relu=relu_en, out_width=8) for C in C_list]
        write_hex(os.path.join(out_dir, "C_exp.hex"), [_flip_rows(C) for C in C_out], pack_width=8)
    else:
        write_hex(os.path.join(out_dir, "C_exp.hex"), [_flip_rows(C) for C in C_list], pack_width=32)

    with open(os.path.join(out_dir, "K_tiles.hex"), "w") as f:
        for k in K_tiles_list:
            f.write(f"{k:x}\n")

    backend = "NumPy" if HAS_NUMPY else "pure-Python fallback"
    print(f"Generated {len(K_tiles_list)} test transactions ({sum(K_tiles_list)} K-tiles) using {backend}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--num-random", type=int, default=1000)
    parser.add_argument("--array-dim", type=int, default=8)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--out-dir", default="verification/test_vectors")
    parser.add_argument("--requant-en", action="store_true")
    parser.add_argument("--requant-shift", type=int, default=0)
    parser.add_argument("--relu-en", action="store_true")
    args = parser.parse_args()
    generate_vectors(
        args.num_random,
        args.array_dim,
        args.seed,
        args.out_dir,
        requant_en=args.requant_en,
        requant_shift=args.requant_shift,
        relu_en=args.relu_en,
    )
