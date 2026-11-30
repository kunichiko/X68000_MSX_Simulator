#include <stdio.h>
#include "ms_z80.h"
#include "../../src/ms_R800.h"

extern ms_z80* context;
extern int ms_test_finished;

ms_io_input_func_ptr ms_io_input_table[256];
ms_io_output_func_ptr ms_io_output_table[256];

unsigned char input_default(unsigned char port) {
	if (context) {
		context->b = ms_cpu_registers_ptr->b;
		context->c = ms_cpu_registers_ptr->c;
		context->d = ms_cpu_registers_ptr->d;
		context->e = ms_cpu_registers_ptr->e;
		return context->port_in(context, port);
	} else {
		return 0xff;
	}
}

void output_default(unsigned char port, unsigned char data) {
	if (context) {
		context->b = ms_cpu_registers_ptr->b;
		context->c = ms_cpu_registers_ptr->c;
		context->d = ms_cpu_registers_ptr->d;
		context->e = ms_cpu_registers_ptr->e;
		context->port_out(context, port, data);
		if (ms_test_finished) {
			ms_cpu_step_break = 1;
		}
	}
}

#ifdef CPU_CORE_MIYU
/* 新しい CPU コアはレジスタ渡しで呼ぶので、引数を積み替える中継 (ms_z80_test_memmap.has) を経由する */
unsigned char io_relay_in(unsigned char port);
void io_relay_out(unsigned char port, unsigned char data);
#define IO_INPUT_HANDLER io_relay_in
#define IO_OUTPUT_HANDLER io_relay_out
#else
#define IO_INPUT_HANDLER input_default
#define IO_OUTPUT_HANDLER output_default
#endif

int ms_iomap_init(void) {
	for (int i = 0; i < 256; i++) {
		ms_io_input_table[i] = IO_INPUT_HANDLER;
		ms_io_output_table[i] = IO_OUTPUT_HANDLER;
	}
	return 1;
}

void ms_iomap_deinit(void) {
}
