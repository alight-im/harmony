find_package(libuv CONFIG REQUIRED)
find_package(llhttp CONFIG REQUIRED)
find_package(simdjson CONFIG REQUIRED)

pkg_check_modules(GATEWAY_CURL REQUIRED IMPORTED_TARGET libcurl)
pkg_check_modules(GATEWAY_QUIC REQUIRED IMPORTED_TARGET
    libngtcp2 libngtcp2_crypto_ossl libnghttp3 openssl>=3.5)

add_library(harmony-gateway-lib STATIC
    src/json.cpp
    src/config.cpp
    src/keys.cpp
    src/upstream.cpp
    src/http_server.cpp
    src/tls.cpp
    src/quic.cpp
    src/quic_stream.cpp
    src/response_builder.cpp
    src/dialect.cpp
    src/anthropic.cpp
    src/chat.cpp
    src/catalog.cpp
    src/models_dev.cpp
    src/opencode.cpp
    src/quota.cpp
    src/exchange.cpp
    src/worker.cpp
    src/api.cpp
    src/login.cpp
)
target_include_directories(harmony-gateway-lib PUBLIC src)
target_compile_features(harmony-gateway-lib PUBLIC cxx_std_26)
target_link_libraries(harmony-gateway-lib PUBLIC
    PkgConfig::GATEWAY_CURL PkgConfig::GATEWAY_QUIC libuv::uv llhttp::llhttp simdjson::simdjson)

add_executable(harmony-gateway src/main.cpp)
target_link_libraries(harmony-gateway PRIVATE harmony-gateway-lib)

add_executable(harmony-gateway-tests tests/dialect_tests.cpp)
target_link_libraries(harmony-gateway-tests PRIVATE harmony-gateway-lib)
add_test(NAME harmony-gateway-tests COMMAND harmony-gateway-tests)
