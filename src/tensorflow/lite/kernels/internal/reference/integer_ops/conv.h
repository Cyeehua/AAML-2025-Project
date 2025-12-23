/* Copyright 2019 The TensorFlow Authors. All Rights Reserved.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
==============================================================================*/
#ifndef TENSORFLOW_LITE_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_
#define TENSORFLOW_LITE_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_

#include <algorithm>

#include "tensorflow/lite/kernels/internal/common.h"
#include "tensorflow/lite/kernels/internal/portable_tensor_utils.h"

#include "tensorflow/lite/micro/micro_log.h"

#include "cfu.h"
#include "perf.h"
namespace tflite {
namespace reference_integer_ops {


#define MAX_OUTPUT_DEPTH 2000
#define MAX_K 8000
#define MAX_NUM_PATCHES 148
#define TILE_SIZE 252


static int8_t  kernel_matrix[MAX_OUTPUT_DEPTH][MAX_K];
static int8_t  im2col_matrix[MAX_K][MAX_NUM_PATCHES];
static int32_t result_matrix[MAX_OUTPUT_DEPTH][MAX_NUM_PATCHES];

// ============================================================================
// TPU Helper Functions
// ============================================================================

// 直接從 kernel_matrix 載入 A tile 到 TPU
// TILE_SIZE=64 時，row_group 從 0 到 15
inline void tpu_load_A_direct(int m_start, int k_start, int M, int K) {
    int num_row_groups = TILE_SIZE / 4;  // 64/4 = 16
    for (int row_group = 0; row_group < num_row_groups; ++row_group) {
        int r0 = m_start + row_group * 4 + 0;
        int r1 = m_start + row_group * 4 + 1;
        int r2 = m_start + row_group * 4 + 2;
        int r3 = m_start + row_group * 4 + 3;
        
        for (int k = 0; k < TILE_SIZE; ++k) {
            int k_idx = k_start + k;
            int index = row_group * TILE_SIZE + k;
            
            uint8_t v0 = (r0 < M && k_idx < K) ? static_cast<uint8_t>(kernel_matrix[r0][k_idx]) : 0;
            uint8_t v1 = (r1 < M && k_idx < K) ? static_cast<uint8_t>(kernel_matrix[r1][k_idx]) : 0;
            uint8_t v2 = (r2 < M && k_idx < K) ? static_cast<uint8_t>(kernel_matrix[r2][k_idx]) : 0;
            uint8_t v3 = (r3 < M && k_idx < K) ? static_cast<uint8_t>(kernel_matrix[r3][k_idx]) : 0;
            
            uint32_t packed = (v0 << 24) | (v1 << 16) | (v2 << 8) | v3;
            cfu_op0(0, packed, index);
        }
    }
}

// 直接從 im2col_matrix 載入 B tile 到 TPU
// TILE_SIZE=64 時，col_group 從 0 到 15
inline void tpu_load_B_direct(int k_start, int n_start, int K, int N) {
    int num_col_groups = TILE_SIZE / 4;  // 64/4 = 16
    for (int col_group = 0; col_group < num_col_groups; ++col_group) {
        int c0 = n_start + col_group * 4 + 0;
        int c1 = n_start + col_group * 4 + 1;
        int c2 = n_start + col_group * 4 + 2;
        int c3 = n_start + col_group * 4 + 3;
        
        for (int k = 0; k < TILE_SIZE; ++k) {
            int k_idx = k_start + k;
            int index = col_group * TILE_SIZE + k;
            
            uint8_t v0 = (k_idx < K && c0 < N) ? static_cast<uint8_t>(im2col_matrix[k_idx][c0]) : 0;
            uint8_t v1 = (k_idx < K && c1 < N) ? static_cast<uint8_t>(im2col_matrix[k_idx][c1]) : 0;
            uint8_t v2 = (k_idx < K && c2 < N) ? static_cast<uint8_t>(im2col_matrix[k_idx][c2]) : 0;
            uint8_t v3 = (k_idx < K && c3 < N) ? static_cast<uint8_t>(im2col_matrix[k_idx][c3]) : 0;
            
            uint32_t packed = (v0 << 24) | (v1 << 16) | (v2 << 8) | v3;
            cfu_op0(1, packed, index);
        }
    }
}

// 設定 K, M, N 並啟動計算
inline void tpu_start() {
    uint32_t kmn = TILE_SIZE | (TILE_SIZE << 8) | (TILE_SIZE << 16);
    cfu_op0(2, kmn, 0);
    cfu_op0(5, 0, 0);
}

// 從 TPU 讀取 C tile 並累加
inline void tpu_read_C_tile_accumulate(int32_t C_acc[TILE_SIZE][TILE_SIZE], int m_valid, int n_valid) {
    for (int m = 0; m < m_valid; ++m) {
        for (int n = 0; n < n_valid; ++n) {
            int index = m + (n / 4) * TILE_SIZE;
            int lane = 3 - (n % 4);
            int32_t val = static_cast<int32_t>(cfu_op0(6, index, lane));
            C_acc[m][n] += val;
        }
    }
}

// ============================================================================
// Software GEMM (optimized with better cache access)
// ============================================================================
inline void software_gemm(int M, int N, int K) {
    for (int m = 0; m < M; ++m) {
        for (int n = 0; n < N; ++n) {
            result_matrix[m][n] = 0;
        }
    }
    
    for (int m = 0; m < M; ++m) {
        for (int k = 0; k < K; ++k) {
            int32_t a_val = static_cast<int32_t>(kernel_matrix[m][k]);
            for (int n = 0; n < N; ++n) {
                result_matrix[m][n] += a_val * static_cast<int32_t>(im2col_matrix[k][n]);
            }
        }
    }
}

// ============================================================================
// TPU Tiled GEMM (正確版本)
// ============================================================================

// 靜態 C 累加緩衝區，避免棧溢出
static int32_t C_acc[TILE_SIZE][TILE_SIZE];

inline void tpu_gemm_tiled(int M, int N, int K) {
    // K < 64 時用軟體
    if (K < 64) {
        software_gemm(M, N, K);
        return;
    }
    
    // 清零結果矩陣
    for (int m = 0; m < M; ++m) {
        for (int n = 0; n < N; ++n) {
            result_matrix[m][n] = 0;
        }
    }
    
    for (int m_start = 0; m_start < M; m_start += TILE_SIZE) {
        int m_valid = (m_start + TILE_SIZE <= M) ? TILE_SIZE : (M - m_start);
        
        for (int n_start = 0; n_start < N; n_start += TILE_SIZE) {
            int n_valid = (n_start + TILE_SIZE <= N) ? TILE_SIZE : (N - n_start);
            
            // 清零 C_acc
            for (int i = 0; i < TILE_SIZE; ++i) {
                for (int j = 0; j < TILE_SIZE; ++j) {
                    C_acc[i][j] = 0;
                }
            }
            
            for (int k_start = 0; k_start < K; k_start += TILE_SIZE) {
                tpu_load_A_direct(m_start, k_start, M, K);
                tpu_load_B_direct(k_start, n_start, K, N);
                tpu_start();
                tpu_read_C_tile_accumulate(C_acc, m_valid, n_valid);
            }
            
            for (int mm = 0; mm < m_valid; ++mm) {
                for (int nn = 0; nn < n_valid; ++nn) {
                    result_matrix[m_start + mm][n_start + nn] = C_acc[mm][nn];
                }
            }
        }
    }
}

// ============================================================================
// Main Convolution Function (int8_t version)
// ============================================================================
inline void ConvPerChannel(
    const ConvParams& params, const int32_t* output_multiplier,
    const int32_t* output_shift, const RuntimeShape& input_shape,
    const int8_t* input_data, const RuntimeShape& filter_shape,
    const int8_t* filter_data, const RuntimeShape& bias_shape,
    const int32_t* bias_data, const RuntimeShape& output_shape,
    int8_t* output_data) {
    
    perf_enable_counter(6);
    
    const int stride_width = params.stride_width;
    const int stride_height = params.stride_height;
    const int dilation_width_factor = params.dilation_width_factor;
    const int dilation_height_factor = params.dilation_height_factor;
    const int pad_width = params.padding_values.width;
    const int pad_height = params.padding_values.height;
    const int32_t input_offset = params.input_offset;
    const int32_t output_offset = params.output_offset;
    const int32_t output_activation_min = params.quantized_activation_min;
    const int32_t output_activation_max = params.quantized_activation_max;

    const int batches = MatchingDim(input_shape, 0, output_shape, 0);
    const int input_depth = input_shape.Dims(3);
    const int output_depth = output_shape.Dims(3);
    const int input_height = input_shape.Dims(1);
    const int input_width = input_shape.Dims(2);
    const int filter_height = filter_shape.Dims(1);
    const int filter_width = filter_shape.Dims(2);
    const int output_height = output_shape.Dims(1);
    const int output_width = output_shape.Dims(2);

    const int M = output_depth;
    const int K = filter_height * filter_width * input_depth;
    const int N = output_height * output_width;

    // Step 1: 建立 kernel_matrix[M][K]
    for (int out_c = 0; out_c < output_depth; ++out_c) {
        int k_idx = 0;
        for (int fh = 0; fh < filter_height; ++fh) {
            for (int fw = 0; fw < filter_width; ++fw) {
                for (int in_c = 0; in_c < input_depth; ++in_c) {
                    int filter_idx = Offset(filter_shape, out_c, fh, fw, in_c);
                    kernel_matrix[out_c][k_idx++] = filter_data[filter_idx];
                }
            }
        }
    }

    for (int batch = 0; batch < batches; ++batch) {
        // Step 2: 建立 im2col_matrix[K][N]
        for (int out_y = 0; out_y < output_height; ++out_y) {
            for (int out_x = 0; out_x < output_width; ++out_x) {
                int n_idx = out_y * output_width + out_x;
                int k_idx = 0;
                
                for (int fh = 0; fh < filter_height; ++fh) {
                    for (int fw = 0; fw < filter_width; ++fw) {
                        int in_y = out_y * stride_height - pad_height + fh * dilation_height_factor;
                        int in_x = out_x * stride_width - pad_width + fw * dilation_width_factor;
                        
                        for (int in_c = 0; in_c < input_depth; ++in_c) {
                            int8_t val;
                            if (in_y >= 0 && in_y < input_height && 
                                in_x >= 0 && in_x < input_width) {
                                int input_idx = Offset(input_shape, batch, in_y, in_x, in_c);
                                val = input_data[input_idx];
                            } else {
                                val = static_cast<int8_t>(-input_offset);
                            }
                            im2col_matrix[k_idx++][n_idx] = val;
                        }
                    }
                }
            }
        }

        // Step 3: TPU GEMM
        tpu_gemm_tiled(M, N, K);

        // Step 4: 後處理並寫入輸出
        for (int out_c = 0; out_c < output_depth; ++out_c) {
            int32_t filter_sum = 0;
            for (int k = 0; k < K; ++k) {
                filter_sum += kernel_matrix[out_c][k];
            }
            
            for (int out_y = 0; out_y < output_height; ++out_y) {
                for (int out_x = 0; out_x < output_width; ++out_x) {
                    int n_idx = out_y * output_width + out_x;
                    
                    int32_t acc = result_matrix[out_c][n_idx];
                    acc += input_offset * filter_sum;
                    
                    if (bias_data) {
                        acc += bias_data[out_c];
                    }
                    
                    acc = MultiplyByQuantizedMultiplier(
                        acc, output_multiplier[out_c], output_shift[out_c]);
                    acc += output_offset;
                    acc = std::max(acc, output_activation_min);
                    acc = std::min(acc, output_activation_max);
                    
                    int output_idx = Offset(output_shape, batch, out_y, out_x, out_c);
                    output_data[output_idx] = static_cast<int8_t>(acc);
                }
            }
        }
    }
    
    perf_disable_counter(6);
}

inline void ConvPerChannelWithPackedInt4Weights(
    const ConvParams& params, const int32_t* output_multiplier,
    const int32_t* output_shift, const RuntimeShape& input_shape,
    const int8_t* input_data, const RuntimeShape& filter_shape,
    const int8_t* filter_input, int8_t* unpacked_filter_data,
    const RuntimeShape& bias_shape, const int32_t* bias_data,
    const RuntimeShape& output_shape, int8_t* output_data) {
  TFLITE_DCHECK(unpacked_filter_data != nullptr);
  tflite::tensor_utils::UnpackDenseInt4IntoInt8(
      filter_input, filter_shape.FlatSize(), unpacked_filter_data);
  ConvPerChannel(params, output_multiplier, output_shift, input_shape,
                 input_data, filter_shape, unpacked_filter_data, bias_shape,
                 bias_data, output_shape, output_data);
}

// Fixed-point per-channel-quantization convolution reference kernel.
// 16-bit data and 8-bit filter
template <typename AccumScalar>
inline void ConvPerChannel(
    const ConvParams& params, const int32_t* output_multiplier,
    const int32_t* output_shift, const RuntimeShape& input_shape,
    const int16_t* input_data, const RuntimeShape& filter_shape,
    const int8_t* filter_data, const RuntimeShape& bias_shape,
    const AccumScalar* bias_data, const RuntimeShape& output_shape,
    int16_t* output_data) {
  // Get parameters.
  const int stride_width = params.stride_width;
  const int stride_height = params.stride_height;
  const int dilation_width_factor = params.dilation_width_factor;
  const int dilation_height_factor = params.dilation_height_factor;
  const int pad_width = params.padding_values.width;
  const int pad_height = params.padding_values.height;

  // Set min and max value of the output.
  const int32_t output_activation_min = params.quantized_activation_min;
  const int32_t output_activation_max = params.quantized_activation_max;

  // Consistency check.
  TFLITE_DCHECK_LE(output_activation_min, output_activation_max);
  TFLITE_DCHECK_EQ(input_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(filter_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(output_shape.DimensionsCount(), 4);
  const int batches = MatchingDim(input_shape, 0, output_shape, 0);
  const int input_depth = input_shape.Dims(3);
  const int output_depth = MatchingDim(filter_shape, 0, output_shape, 3);
  if (bias_data) {
    TFLITE_DCHECK_EQ(bias_shape.FlatSize(), output_depth);
  }

  // Check dimensions of the tensors.
  const int input_height = input_shape.Dims(1);
  const int input_width = input_shape.Dims(2);
  const int filter_height = filter_shape.Dims(1);
  const int filter_width = filter_shape.Dims(2);
  const int filter_input_depth = filter_shape.Dims(3);
  const int groups = input_depth / filter_input_depth;
  TFLITE_DCHECK_EQ(input_depth % filter_input_depth, 0);
  const int filters_per_group = output_depth / groups;
  const int output_height = output_shape.Dims(1);
  const int output_width = output_shape.Dims(2);
  for (int batch = 0; batch < batches; ++batch) {
    for (int out_y = 0; out_y < output_height; ++out_y) {
      const int in_y_origin = (out_y * stride_height) - pad_height;
      for (int out_x = 0; out_x < output_width; ++out_x) {
        const int in_x_origin = (out_x * stride_width) - pad_width;
        for (int out_channel = 0; out_channel < output_depth; ++out_channel) {
          auto group = out_channel / filters_per_group;
          AccumScalar acc = 0;
          for (int filter_y = 0; filter_y < filter_height; ++filter_y) {
            const int in_y = in_y_origin + dilation_height_factor * filter_y;
            for (int filter_x = 0; filter_x < filter_width; ++filter_x) {
              const int in_x = in_x_origin + dilation_width_factor * filter_x;

              // Zero padding by omitting the areas outside the image.
              const bool is_point_inside_image =
                  (in_x >= 0) && (in_x < input_width) && (in_y >= 0) &&
                  (in_y < input_height);

              if (!is_point_inside_image) {
                continue;
              }

              for (int in_channel = 0; in_channel < filter_input_depth;
                   ++in_channel) {
                int32_t input_val =
                    input_data[Offset(input_shape, batch, in_y, in_x,
                                      in_channel + group * filter_input_depth)];
                int32_t filter_val = filter_data[Offset(
                    filter_shape, out_channel, filter_y, filter_x, in_channel)];
                // Accumulate with 64 bits accumulator.
                // int64_t += int8_t * int16_t so the highest value we can
                // get from each accumulation is [-127, 127] * ([-32768,
                // 32767] -
                // [-32768, 32767]), which is [-8322945, 8322945].
                // log2(8322945) = 22.99.
                acc += filter_val * input_val;
              }
            }
          }
          if (bias_data) {
            acc += bias_data[out_channel];
          }
          int32_t scaled_acc = MultiplyByQuantizedMultiplier(
              acc, output_multiplier[out_channel], output_shift[out_channel]);
          scaled_acc = std::max(scaled_acc, output_activation_min);
          scaled_acc = std::min(scaled_acc, output_activation_max);
          output_data[Offset(output_shape, batch, out_y, out_x, out_channel)] =
              static_cast<int16_t>(scaled_acc);
        }
      }
    }
  }
}

}  // namespace reference_integer_ops
}  // namespace tflite

#endif  // TENSORFLOW_LITE_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_
