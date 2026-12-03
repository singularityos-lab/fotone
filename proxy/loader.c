void fotone_proxy_initialize(void);

void (*const fotone_proxy_load)(void)
    __attribute__((section(".init_array"), used)) = fotone_proxy_initialize;
