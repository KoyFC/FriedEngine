#pragma once

// What Jolt asks of a platform it does not know: the Switch, the 3DS and the
// Vita, whose compilers define none of the systems Core.h looks for. The
// engine steps the physics on one thread, with JobSystemSingleThreaded, so
// nothing here has another thread to wait for and the locks are empty.

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <type_traits>

struct FriedJoltNoLock
{
};

#define JPH_BREAKPOINT __builtin_trap()

#define JPH_PLATFORM_BLUE_GET_TICKS() ((uint64_t)std::chrono::steady_clock::now().time_since_epoch().count())

#define JPH_PLATFORM_BLUE_MUTEX FriedJoltNoLock
#define JPH_PLATFORM_BLUE_MUTEX_INIT(mutex) ((void)(mutex))
#define JPH_PLATFORM_BLUE_MUTEX_DESTROY(mutex) ((void)(mutex))
#define JPH_PLATFORM_BLUE_MUTEX_TRYLOCK(mutex) ((void)(mutex), true)
#define JPH_PLATFORM_BLUE_MUTEX_LOCK(mutex) ((void)(mutex))
#define JPH_PLATFORM_BLUE_MUTEX_UNLOCK(mutex) ((void)(mutex))

#define JPH_PLATFORM_BLUE_RWLOCK FriedJoltNoLock
#define JPH_PLATFORM_BLUE_RWLOCK_INIT(lock) ((void)(lock))
#define JPH_PLATFORM_BLUE_RWLOCK_DESTROY(lock) ((void)(lock))
#define JPH_PLATFORM_BLUE_RWLOCK_TRYWLOCK(lock) ((void)(lock), true)
#define JPH_PLATFORM_BLUE_RWLOCK_TRYRLOCK(lock) ((void)(lock), true)
#define JPH_PLATFORM_BLUE_RWLOCK_WLOCK(lock) ((void)(lock))
#define JPH_PLATFORM_BLUE_RWLOCK_WUNLOCK(lock) ((void)(lock))
#define JPH_PLATFORM_BLUE_RWLOCK_RLOCK(lock) ((void)(lock))
#define JPH_PLATFORM_BLUE_RWLOCK_RUNLOCK(lock) ((void)(lock))

#define JPH_PLATFORM_BLUE_SEMAPHORE FriedJoltNoLock
#define JPH_PLATFORM_BLUE_SEMAPHORE_INIT(semaphore) ((void)(semaphore), true)
#define JPH_PLATFORM_BLUE_SEMAPHORE_DESTROY(semaphore) ((void)(semaphore))
#define JPH_PLATFORM_BLUE_SEMAPHORE_SIGNAL(semaphore, count) ((void)(semaphore), (void)(count))
#define JPH_PLATFORM_BLUE_SEMAPHORE_WAIT(semaphore, count) ((void)(semaphore), (void)(count))

// The 3DS's compiler makes uint32_t a long and size_t an int, where Jolt
// takes them for the same type and so compares an unsigned int with a
// uint32_t. These let it, for types of one size and one signedness.
namespace JPH
{
    template <typename A, typename B>
    using SameWidthInteger = std::enable_if_t<!std::is_same<A, B>::value && std::is_integral<A>::value && std::is_integral<B>::value && sizeof(A) == sizeof(B) &&
                                                  std::is_signed<A>::value == std::is_signed<B>::value,
                                              A>;

    template <typename A, typename B>
    constexpr SameWidthInteger<A, B> min(A a, B b)
    {
        return std::min<A>(a, (A)b);
    }

    template <typename A, typename B>
    constexpr SameWidthInteger<A, B> max(A a, B b)
    {
        return std::max<A>(a, (A)b);
    }
}
