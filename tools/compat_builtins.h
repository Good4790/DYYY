/* 仅用于本机 Linux 工具链（clang 11，无 compiler-rt builtins）：
   每个 TU 各自内联一份可用性判定，避免 ___isOSVersionAtLeast 未定义。
   TARGET 已锁 iOS 14+，一律返回真。 */
#ifndef DYYY_COMPAT_BUILTINS_H
#define DYYY_COMPAT_BUILTINS_H
static inline int __isOSVersionAtLeast(int major, int minor, int patch) {
    (void)major; (void)minor; (void)patch;
    return 1;
}
#endif
