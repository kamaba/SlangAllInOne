/* =========================================================================
 * sl_stb_impl.c —— macOS 独立 dylib 构建下的 stb_image 唯一编译点
 *
 * 背景：Pipeline/sl_texture.c 在非 Win32 分支用 stb_image 解码图片。
 * wasm 构建把 render 与 image 等库静态同链，STB_IMAGE_IMPLEMENTATION 由
 * Image/cvm_image_lib/Codec/sl_image_stb.c 统一提供，避免双实例；
 * 而 macOS 按模块各自产出独立 sl_render_lib.dylib（运行期 dlopen，符号
 * 不跨 dylib 解析），因此在本库内自带一份 stb 实现。
 *
 * 仅 __APPLE__ 编译；Windows 走 WIC 分支、wasm 走 image 同链，均不编本文件。
 * ========================================================================= */
#if defined(__APPLE__)

#define STBI_ASSERT(x) ((void)0)
#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"

#endif /* __APPLE__ */
