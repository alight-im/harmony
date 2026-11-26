#ifndef HARMONY_IMAGE_FIT_H
#define HARMONY_IMAGE_FIT_H

// Images as the model takes them. Providers shrink anything past about 1568
// pixels on its long edge anyway, and Anthropic refuses an image over 2000
// pixels once a request holds more than 20, so a long conversation of phone
// screenshots stops answering. Fitting each image first costs nothing the
// model would have seen.

#include <string>

namespace harmony {

// The longest edge an image is sent at.
constexpr int model_image_edge = 1568;

// A JPEG, as base64, scaled down so neither edge passes `model_image_edge`.
// Anything else, or a JPEG that already fits or cannot be read, comes back
// as it was.
std::string fit_image_for_model(const std::string &base64, const std::string &mime);

}  // namespace harmony

#endif
