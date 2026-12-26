#include <stdint.h>

/// Counts how often each place in the code ran since the last call. Returns how many of these counts
/// are new: a place that never ran before, or one that never ran this often.
///
/// Only sees code that was compiled with `-sanitize-coverage=edge,trace-pc-guard`.
int32_t coverage_take_new(void);
