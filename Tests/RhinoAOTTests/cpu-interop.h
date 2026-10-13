#include <stdint.h>
#include <time.h>
#include <unistd.h>
static int64_t proof_thread_cpu_ns(void) {
    #ifdef PROOF_CPU_FAULT
    return -1;
    #else
    struct timespec value;
    if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &value) != 0) return -1;
    return (int64_t)value.tv_sec * INT64_C(1000000000) + value.tv_nsec;
    #endif
}
static void proof_budget_sleep(int32_t micros) { usleep((useconds_t) micros); }
