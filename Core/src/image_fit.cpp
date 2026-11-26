#include "harmony/image_fit.h"

#include <turbojpeg.h>

#include <algorithm>
#include <optional>
#include <vector>

#include "harmony/encoding.h"

namespace harmony {
namespace {

constexpr int jpeg_quality = 85;

struct Handle {
    tjhandle value;
    ~Handle() {
        if (value) {
            tjDestroy(value);
        }
    }
};

// The largest of libjpeg-turbo's scaling factors that brings the long edge
// within bounds. Decoding at a scale is the DCT's own downsampling: cheaper
// than decoding whole, and as sharp as a resample.
std::optional<tjscalingfactor> fitting_scale(int width, int height) {
    int count = 0;
    tjscalingfactor *factors = tjGetScalingFactors(&count);
    std::optional<tjscalingfactor> best;
    for (int i = 0; factors && i < count; ++i) {
        tjscalingfactor factor = factors[i];
        if (factor.num >= factor.denom) {
            continue;
        }
        if (std::max(TJSCALED(width, factor), TJSCALED(height, factor)) > model_image_edge) {
            continue;
        }
        if (!best || factor.num * best->denom > best->num * factor.denom) {
            best = factor;
        }
    }
    return best;
}

}  // namespace

std::string fit_image_for_model(const std::string &base64, const std::string &mime) {
    if (mime != "image/jpeg" && mime != "image/jpg") {
        return base64;
    }
    std::optional<std::string> bytes = base64_decode(base64);
    if (!bytes) {
        return base64;
    }
    auto *source = reinterpret_cast<unsigned char *>(bytes->data());
    unsigned long size = bytes->size();

    Handle decoder{tjInitDecompress()};
    int width = 0, height = 0, subsampling = 0, colorspace = 0;
    if (!decoder.value ||
        tjDecompressHeader3(decoder.value, source, size, &width, &height, &subsampling, &colorspace) != 0) {
        return base64;
    }
    if (std::max(width, height) <= model_image_edge) {
        return base64;
    }
    std::optional<tjscalingfactor> fitting = fitting_scale(width, height);
    if (!fitting) {
        return base64;
    }
    tjscalingfactor scale = *fitting;
    int scaled_width = TJSCALED(width, scale);
    int scaled_height = TJSCALED(height, scale);
    std::vector<unsigned char> pixels(static_cast<std::size_t>(scaled_width) * scaled_height * 3);
    if (tjDecompress2(decoder.value, source, size, pixels.data(), scaled_width, 0, scaled_height, TJPF_RGB,
                      TJFLAG_ACCURATEDCT) != 0) {
        return base64;
    }

    Handle encoder{tjInitCompress()};
    unsigned char *encoded = nullptr;
    unsigned long encoded_size = 0;
    if (!encoder.value || tjCompress2(encoder.value, pixels.data(), scaled_width, 0, scaled_height, TJPF_RGB,
                                      &encoded, &encoded_size, TJSAMP_420, jpeg_quality, TJFLAG_ACCURATEDCT) != 0) {
        tjFree(encoded);
        return base64;
    }
    std::string fitted(reinterpret_cast<char *>(encoded), encoded_size);
    tjFree(encoded);
    return base64_encode(fitted);
}

}  // namespace harmony
