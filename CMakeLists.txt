cmake_minimum_required(VERSION 3.20)
project(harmony_pre_klf CXX)

set(CMAKE_CXX_STANDARD 26)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Debug)
endif()

add_compile_options(-Wall -Wextra)

enable_testing()

find_package(PkgConfig REQUIRED)

# HTTP/3 needs a libcurl built with ngtcp2 and nghttp3, and OpenSSL 3.5 or
# newer for QUIC. Homebrew keeps both out of the default search path.
if(APPLE)
    foreach(formula curl openssl@3 jpeg-turbo)
        execute_process(COMMAND brew --prefix ${formula} OUTPUT_VARIABLE prefix
                        OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
        if(prefix)
            set(ENV{PKG_CONFIG_PATH} "${prefix}/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
        endif()
    endforeach()
endif()

add_subdirectory(core)
add_subdirectory(gateway)
