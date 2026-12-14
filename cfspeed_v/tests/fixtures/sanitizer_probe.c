/* Intentional test-only UB: the CI negative control must fail under UBSan.
 * It is never linked into the production CLI or SDK. */
static void target(int value) { (void)value; }
int main(void) {
    void (*call)(void) = (void (*)(void))target;
    call();
    return 0;
}
