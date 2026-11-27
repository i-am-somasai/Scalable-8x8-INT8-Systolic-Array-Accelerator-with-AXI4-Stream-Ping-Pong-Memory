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
