/* each part's own start function becomes one that se1_main.c calls */
#include <linux/init.h>
#include <linux/module.h>
#undef module_init
#undef module_exit
#undef arch_initcall
#define module_init(fn)   int se1_init_##fn(void); int __init se1_init_##fn(void) { return fn(); }
#define arch_initcall(fn) module_init(fn)
#define module_exit(fn)   void se1_exit_##fn(void); void se1_exit_##fn(void) { fn(); }
