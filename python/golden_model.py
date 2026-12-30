try:
    import numpy as np
    HAS_NUMPY = True
except ImportError:
    np = None
    HAS_NUMPY = False


def compute_systolic_matmul(A, B):
    """
    Golden Reference Model for the NxN Systolic Accelerator.

    Accepts either NumPy int8 2D arrays or nested Python lists of signed ints.
    Returns INT32 matrix multiplication result (same container type as inputs).
    """
    if HAS_NUMPY and isinstance(A, np.ndarray) and isinstance(B, np.ndarray):
        assert A.dtype == np.int8, "Matrix A must be INT8"
        assert B.dtype == np.int8, "Matrix B must be INT8"
        return np.dot(A.astype(np.int32), B.astype(np.int32))

    rows = len(A)
    k_dim = len(A[0])
    cols = len(B[0])
    assert len(B) == k_dim, "Inner dimensions must match"

    C = [[0] * cols for _ in range(rows)]
    for i in range(rows):
        a_row = A[i]
        c_row = C[i]
        for k in range(k_dim):
            a_ik = int(a_row[k])
            b_row = B[k]
            for j in range(cols):
                c_row[j] += a_ik * int(b_row[j])
    return C


def requantize_value(val, shift=0, relu=False, out_width=8):
    """
    Requantize a single signed integer accumulator matching rtl/axi/output_requant.sv:
    arithmetic right shift with round-to-nearest (half up), optional ReLU, and
    signed saturation to [-2^(out_width-1), 2^(out_width-1)-1].
    """
    if shift < 0:
        raise ValueError("shift must be non-negative")
    x = int(val)
    if shift > 0:
        shifted = (x + (1 << (shift - 1))) >> shift
    else:
        shifted = x
    if relu and shifted < 0:
        return 0
    min_val = -(1 << (out_width - 1))
    max_val = (1 << (out_width - 1)) - 1
    if shifted > max_val:
        return max_val
    if shifted < min_val:
        return min_val
    return shifted


def requantize_matrix(mat, shift=0, relu=False, out_width=8):
    """
    Apply requantize_value elementwise to a 2D NumPy array or nested Python list.
    """
    if shift < 0:
        raise ValueError("shift must be non-negative")
    min_val = -(1 << (out_width - 1))
    max_val = (1 << (out_width - 1)) - 1
    if HAS_NUMPY and isinstance(mat, np.ndarray):
        x = mat.astype(np.int64)
        if shift > 0:
            shifted = (x + (1 << (shift - 1))) >> shift
        else:
            shifted = x
        if relu:
            shifted = np.maximum(shifted, 0)
        clamped = np.clip(shifted, min_val, max_val)
        return clamped.astype(np.int8) if out_width == 8 else clamped.astype(np.int32)
    return [[requantize_value(v, shift=shift, relu=relu, out_width=out_width) for v in row] for row in mat]
