#include "endpoint.hpp"
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <format>
#include <stdexcept>

namespace battle::platform {
namespace {
// Nothing waits for a client, no helper inherits it, and one that has gone does not end the game.
#ifdef __APPLE__
constexpr int sendFlags = 0;
#else
constexpr int sendFlags = MSG_NOSIGNAL;
#endif
void detach(int handle) {
#ifdef __APPLE__
  const int on = 1, room = 1 << 20;
  setsockopt(handle, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
  // A reply leaves in pieces, one with each frame. In the usual 8 KB, a picture would take half a minute.
  setsockopt(handle, SOL_SOCKET, SO_SNDBUF, &room, sizeof(room));
#endif
  fcntl(handle, F_SETFD, FD_CLOEXEC);
  fcntl(handle, F_SETFL, fcntl(handle, F_GETFL, 0) | O_NONBLOCK);
}
}  // namespace
struct Endpoint::State {
  int listener = -1, client = -1;
  std::string path, request;
  std::vector<uint8_t> response;
  size_t sent = 0;

  void reset() {
    if (client >= 0)
      close(client);
    client = -1;
    sent = 0;
    request.clear();
    response.clear();
  }
  ~State() {
    reset();
    if (listener >= 0) {
      close(listener);
      unlink(path.c_str());
    }
  }
};
Endpoint::Endpoint() : state(std::make_unique<State>()) {
  auto& s = *state;
  const char* folder = std::getenv("XDG_RUNTIME_DIR");
  s.path = std::format("{}/hearth-and-levy-{}.sock", folder && *folder ? folder : "/tmp", getpid());
  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  if (s.path.size() >= sizeof(address.sun_path))
    throw std::runtime_error("The path of the local game controller is too long.");
  std::memcpy(address.sun_path, s.path.c_str(), s.path.size() + 1);
  const int listener = socket(AF_UNIX, SOCK_STREAM, 0);
  if (listener < 0)
    throw std::runtime_error("Cannot create the local game controller.");
  detach(listener);
  unlink(s.path.c_str());
  // Only the owner of this process may connect.
  const mode_t old = umask(0177);
  const bool ready = bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address)) == 0;
  umask(old);
  if (!ready || listen(listener, 1) != 0) {
    close(listener);
    throw std::runtime_error("Cannot open the local game controller.");
  }
  s.listener = listener;
}
Endpoint::~Endpoint() = default;
void Endpoint::poll(const Answer& answer) {
  auto& s = *state;
  if (s.client < 0) {
    s.client = accept(s.listener, nullptr, nullptr);
    if (s.client < 0)
      return;
    detach(s.client);
  }
  const auto waiting = [] { return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR; };
  char buffer[requestLimit];
  if (s.response.empty()) {
    // A request starts with its length as well.
    const ssize_t n = recv(s.client, buffer, sizeof(buffer), 0);
    if (n <= 0) {
      if (n == 0 || !waiting())
        s.reset();
      return;
    }
    s.request.append(buffer, size_t(n));
    uint32_t length = 0;
    if (s.request.size() < sizeof(length))
      return;
    std::memcpy(&length, s.request.data(), sizeof(length));
    if (length > requestLimit) {
      s.reset();
      return;
    }
    if (s.request.size() < sizeof(length) + length)
      return;
    s.response = answer(s.request.substr(sizeof(length), length));
    s.sent = 0;
  }
  while (s.sent < s.response.size()) {
    const ssize_t n = send(s.client, s.response.data() + s.sent, s.response.size() - s.sent, sendFlags);
    if (n <= 0) {
      if (n == 0 || !waiting())
        s.reset();
      return;
    }
    s.sent += size_t(n);
  }
  // The client closes once the whole reply has arrived.
  if (const ssize_t n = recv(s.client, buffer, sizeof(buffer), 0); n >= 0 || !waiting())
    s.reset();
}
}  // namespace battle::platform
