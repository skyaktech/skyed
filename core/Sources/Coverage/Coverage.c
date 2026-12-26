#include "Coverage.h"

#include <stddef.h>

// The compiler calls the two functions that start with __sanitizer: the first with a number to
// fill in for every place in the code, and the second whenever such a place runs.

enum { PLACES = 1 << 18 };
static uint32_t places, ran_count, ran[PLACES];
static uint8_t counts[PLACES], seen[PLACES];

void __sanitizer_cov_trace_pc_guard_init(uint32_t *start, uint32_t *stop) {
  if (start == stop || *start) return;
  for (uint32_t *guard = start; guard < stop && places + 1 < PLACES; guard++) *guard = ++places;
}

void __sanitizer_cov_trace_pc_guard(uint32_t *guard) {
  uint32_t place = *guard;
  if (!place) return;
  if (!counts[place] && ran_count < PLACES) ran[ran_count++] = place;
  if (counts[place] < 255) counts[place]++;
}

int32_t coverage_take_new(void) {
  int32_t new_counts = 0;
  for (uint32_t index = 0; index < ran_count; index++) {
    uint32_t place = ran[index];
    // One bit for each of 1, 2-3, 4-7 and so on, so a loop doesn't look new on every round.
    uint8_t size = (uint8_t)(1 << (31 - __builtin_clz(counts[place])));
    if (!(seen[place] & size)) {
      seen[place] |= size;
      new_counts++;
    }
    counts[place] = 0;
  }
  ran_count = 0;
  return new_counts;
}
