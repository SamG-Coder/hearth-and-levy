// What Linux and macOS do alike. The rest is in the file of each system.
#include "system.hpp"
#include <fcntl.h>
#include <unistd.h>
#include <array>
#include <csignal>
#include <cstring>
#include <ctime>

namespace battle::platform {
namespace {
std::array<char, 4096> report{};
void crashed(int code) {
  // Only plain system calls are safe here.
  const auto say = [](int out, const char* text) { [[maybe_unused]] const auto n = write(out, text, std::strlen(text)); };
  const char* what = code == SIGSEGV || code == SIGBUS ? "invalid memory access" : code == SIGABRT ? "failed check" : code == SIGFPE ? "invalid arithmetic" : "illegal instruction";
  for (const int out : {2, report[0] ? ::open(report.data(), O_WRONLY | O_CREAT | O_APPEND, 0600) : -1})
    if (out >= 0) {
      say(out, "Hearth & Levy stopped because of an unexpected problem: ");
      say(out, what);
      say(out, "\n");
    }
  signal(code, SIG_DFL);
  raise(code);
}
}  // namespace

int processId() { return int(getpid()); }
void binaryOutput() {}
void joinConsole() {}
void catchCrashes(std::filesystem::path folder) {
  const auto file = (folder / "crash.txt").string();
  if (!folder.empty() && file.size() < report.size())
    std::memcpy(report.data(), file.c_str(), file.size() + 1);
  for (int code : {SIGSEGV, SIGBUS, SIGABRT, SIGFPE, SIGILL})
    signal(code, crashed);
}
void rest(double seconds) {
  if (seconds > 0) {
    timespec time{time_t(seconds), long((seconds - double(time_t(seconds))) * 1e9)};
    nanosleep(&time, nullptr);
  }
}
}  // namespace battle::platform
