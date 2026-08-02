#include <stdio.h>

void test_codec(void);
int test_codec_failures(void);
void test_behavior(void);
int test_behavior_failures(void);
void test_deterrent(void);
int test_deterrent_failures(void);
void test_nmea(void);
int test_nmea_failures(void);
void test_storage(void);
int test_storage_failures(void);

int main(void) {
  printf("=== LivestokOS collar-v1 host tests ===\n");
  test_codec();
  test_behavior();
  test_deterrent();
  test_nmea();
  test_storage();

  int fails = test_codec_failures() + test_behavior_failures() + test_deterrent_failures() +
              test_nmea_failures() + test_storage_failures();
  if (fails) {
    fprintf(stderr, "\n%d FAILURE(S)\n", fails);
    return 1;
  }
  printf("\nAll tests passed.\n");
  return 0;
}
