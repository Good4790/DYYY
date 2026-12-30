/* Linux 工具链（clang 11，未带 compiler-rt builtins）专用：
   补齐 clang 可用性检查所需的 ___isOSVersionAtLeast。
   仅通过本地 Makefile.local 的 DYYY_EXTRA_FILES 挂入，macOS/CI 构建不包含本文件。 */
int __isOSVersionAtLeast(int major, int minor, int patch) {
    (void)major; (void)minor; (void)patch;
    return 1;
}
