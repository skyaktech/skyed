void skyed_start_driver(void);

__attribute__((constructor)) static void load(void) { skyed_start_driver(); }
