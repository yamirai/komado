// SPDX-License-Identifier: Apache-2.0

/** D1 binds at most 100 values per statement; every batched query stays under it. */
export const D1_MAX_BOUND_VALUES = 100;

/** IDs per IN list, with room for the statement's other values. */
export const IN_LIST_SIZE = D1_MAX_BOUND_VALUES / 2;
