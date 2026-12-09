enable_language(C)

set(RNNOISE_DIR "${CMAKE_CURRENT_LIST_DIR}")

add_library(flutter_webrtc_rnnoise STATIC
  "${RNNOISE_DIR}/src/celt_lpc.c"
  "${RNNOISE_DIR}/src/denoise.c"
  "${RNNOISE_DIR}/src/kiss_fft.c"
  "${RNNOISE_DIR}/src/nnet.c"
  "${RNNOISE_DIR}/src/nnet_default.c"
  "${RNNOISE_DIR}/src/parse_lpcnet_weights.c"
  "${RNNOISE_DIR}/src/pitch.c"
  "${RNNOISE_DIR}/src/rnn.c"
  "${RNNOISE_DIR}/src/rnnoise_data.c"
  "${RNNOISE_DIR}/src/rnnoise_tables.c"
)

target_include_directories(flutter_webrtc_rnnoise
  PUBLIC "${RNNOISE_DIR}/include"
  PRIVATE "${RNNOISE_DIR}/src"
)

set_target_properties(flutter_webrtc_rnnoise PROPERTIES
  POSITION_INDEPENDENT_CODE ON
  C_VISIBILITY_PRESET hidden
)

if(MSVC)
  target_compile_definitions(flutter_webrtc_rnnoise PRIVATE
    OPUS_X86_MAY_HAVE_SSE OPUS_X86_MAY_HAVE_SSE2 _CRT_SECURE_NO_WARNINGS)
  target_compile_options(flutter_webrtc_rnnoise PRIVATE /w /O2)
else()
  target_compile_options(flutter_webrtc_rnnoise PRIVATE -w -O2)
  target_link_libraries(flutter_webrtc_rnnoise PRIVATE m)
endif()
