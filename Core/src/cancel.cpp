#include "harmony/cancel.h"

#include <utility>

namespace harmony {
namespace {

thread_local std::function<bool()> scoped_cancelled;

}  // namespace

CancelScope::CancelScope(std::function<bool()> cancelled) : previous_(std::move(scoped_cancelled)) {
    scoped_cancelled = std::move(cancelled);
}

CancelScope::~CancelScope() {
    scoped_cancelled = std::move(previous_);
}

bool turn_cancelled() {
    return scoped_cancelled && scoped_cancelled();
}

}  // namespace harmony
