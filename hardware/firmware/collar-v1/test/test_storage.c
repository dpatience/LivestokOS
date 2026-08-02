#include "storage.h"

#include <stdio.h>
#include <string.h>

static int g_fail;

static void expect_eq(const char *name, size_t got, size_t exp) {
  if (got != exp) {
    fprintf(stderr, "FAIL %s got=%zu exp=%zu\n", name, got, exp);
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

void test_storage(void) {
  storage_init();
  uint8_t f1[14];
  memset(f1, 0xAA, 14);
  uint8_t f2[14];
  memset(f2, 0xBB, 14);

  storage_push(f1);
  storage_push(f2);
  expect_eq("count2", storage_count(), 2);

  uint8_t out[42];
  size_t bytes = 0;
  size_t n = storage_pop_concat(out, sizeof(out), &bytes);
  expect_eq("pop_n", n, 2);
  expect_eq("pop_bytes", bytes, 28);
  expect_eq("empty", storage_count(), 0);
  expect_eq("order0", out[0], 0xAA);
  expect_eq("order1", out[14], 0xBB);
}

int test_storage_failures(void) {
  return g_fail;
}
