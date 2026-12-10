// Gives Swift access to the Mac's own printing library (CUPS), so the app can print and
// read printer status in-process instead of running lp, lpstat, cancel and ipptool.
#include <cups/cups.h>
#include <cups/ipp.h>
#include <cups/http.h>
