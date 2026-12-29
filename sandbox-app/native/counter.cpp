#include "counter.h"

#include <bit>

int sandbox_counter_next(int count)
{
    // The step is the number of bits the count takes, so it grows as the count does.
    return count + static_cast<int>(std::bit_width(static_cast<unsigned>(count) | 1u));
}
