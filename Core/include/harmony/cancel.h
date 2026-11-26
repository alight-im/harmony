#ifndef HARMONY_CANCEL_H
#define HARMONY_CANCEL_H

#include <functional>

namespace harmony {

// While alive, this thread's turn can be stopped: the requests, commands and
// computer tool calls it makes check `cancelled` and give up early. Sub-agents
// run on the same thread, so theirs stop too.
class CancelScope {
public:
    explicit CancelScope(std::function<bool()> cancelled);
    ~CancelScope();
    CancelScope(const CancelScope &) = delete;
    CancelScope &operator=(const CancelScope &) = delete;

private:
    std::function<bool()> previous_;
};

// Whether this thread's turn was stopped.
bool turn_cancelled();

}  // namespace harmony

#endif
