#include "system.hpp"
#include <fcntl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <cstdlib>
#include <fstream>
#include <initializer_list>
#include <vector>

namespace battle::platform {
namespace {
// Starts a helper of the desktop. Waiting is only useful for a dialog.
bool start(std::initializer_list<std::string> words, bool wait) {
  std::vector<std::string> text(words);
  std::vector<char*> arguments;
  for (auto& word : text)
    arguments.push_back(word.data());
  arguments.push_back(nullptr);
  int answer[2]{};
  if (pipe2(answer, O_CLOEXEC))
    return false;
  const pid_t child = fork();
  if (child < 0) {
    close(answer[0]);
    close(answer[1]);
    return false;
  }
  if (!child) {
    if (!wait && (setsid(), fork()))
      _exit(0);  // the helper then outlives the game without a parent
    const int nothing = ::open("/dev/null", O_RDWR);
    dup2(nothing, 0);
    dup2(nothing, 1);
    dup2(nothing, 2);
    execvp(arguments[0], arguments.data());
    const char failed = 1;
    [[maybe_unused]] const auto told = write(answer[1], &failed, 1);
    _exit(127);
  }
  close(answer[1]);
  char failed = 0;
  const bool missing = read(answer[0], &failed, 1) == 1;
  close(answer[0]);
  int status = 0;
  waitpid(child, &status, 0);
  return !missing;
}
}  // namespace

std::filesystem::path installDirectory() {
  static const auto folder = std::filesystem::read_symlink("/proc/self/exe").parent_path();
  return folder;
}
std::filesystem::path userDirectory() {
  if (const char* data = std::getenv("XDG_DATA_HOME"); data && data[0] == '/')
    return std::filesystem::path(data) / "hearth-and-levy";
  if (const char* home = std::getenv("HOME"); home && home[0] == '/')
    return std::filesystem::path(home) / ".local" / "share" / "hearth-and-levy";
  return {};
}
void alert(std::string_view title, std::string_view text) {
  const std::string heading(title), body(text);
  if (!std::getenv("DISPLAY") && !std::getenv("WAYLAND_DISPLAY"))
    return;
  start({"zenity", "--error", "--no-markup", "--title=" + heading, "--text=" + body}, true) ||
      start({"kdialog", "--title", heading, "--error", body}, true) || start({"xmessage", "-center", body}, true);
}
bool reveal(const std::filesystem::path& folder) { return start({"xdg-open", folder.string()}, false); }
std::string systemName() {
  std::ifstream in("/etc/os-release");
  for (std::string line; std::getline(in, line);)
    if (line.starts_with("PRETTY_NAME=")) {
      auto name = line.substr(12);
      std::erase(name, '"');
      return name;
    }
  return "Linux";
}
}  // namespace battle::platform
