/* =========================================================================
 * sl_gdi_cg.c —— macOS CoreGraphics/CoreText 绘图兼容层
 *
 * 与 Platform/sl_gdi.c（Windows GDI）同 ABI、同像素契约的 Mac 实现：
 *   - CGBitmapContext 离屏 32bpp，内存字节序 B,G,R,A（与 Windows DIB
 *     一致：kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little）；
 *   - 经 CTM 翻转到 top-down 用户坐标系，调用方坐标与 GDI 版同向；
 *   - 关闭抗锯齿，1px 线段按像素中心 +0.5 对齐，尽量贴合 GDI 光栅结果；
 *   - 颜色 = 0xAARRGGBB；绘制类操作后沿用 slr_gdi_apply_opaque 语义：
 *     非黑像素 alpha 统一置 255，clear 的 alpha 原样生效；
 *   - to_rgba 负责 BGRA -> RGBA8 top-down 交换。
 *
 * 仅在 __APPLE__ 构建；Windows 仍编 sl_gdi.c，非 Apple/非 Win 走其空桩。
 * 本文件自包含（只依赖 vm_sl_render.h 与系统框架），可先于 RHI/GL 后端
 * 单独编成 sl_render_lib.dylib 提供 GDI 画布面。
 * ========================================================================= */
#include "vm_sl_render.h"

#if defined(__APPLE__)

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

typedef struct SlrGdiCanvas
{
    int w;
    int h;
    unsigned char* bits;          /* B,G,R,A top-down */
    CGColorSpaceRef color_space;
    CGContextRef ctx;
} SlrGdiCanvas;

/* ---- 颜色拆解：入参 0xAARRGGBB ---- */
static void slc_split( int rgba, CGFloat* r, CGFloat* g, CGFloat* b, CGFloat* a )
{
    unsigned int v = (unsigned int)rgba;
    *r = (CGFloat)( ( v >> 16 ) & 255 ) / 255.0;
    *g = (CGFloat)( ( v >> 8 ) & 255 ) / 255.0;
    *b = (CGFloat)( v & 255 ) / 255.0;
    *a = (CGFloat)( ( v >> 24 ) & 255 ) / 255.0;
}

/* GDI 画笔只吃 RGB；绘制类操作按不透明处理（alpha 由 apply_opaque 收口）。
 * 必须用 SetRGB*Color 直接写入上下文色空间：CGColorCreateGenericRGB 产出的
 * 是 sRGB 色，画进 DeviceRGB（P3 屏）位图时会触发色域转换导致纯色偏通道。 */
static void slc_set_stroke( SlrGdiCanvas* c, int rgba )
{
    CGFloat r, g, b, a;
    slc_split( rgba, &r, &g, &b, &a );
    (void)a;
    CGContextSetRGBStrokeColor( c->ctx, r, g, b, 1.0 );
}

static void slc_set_fill( SlrGdiCanvas* c, int rgba )
{
    CGFloat r, g, b, a;
    slc_split( rgba, &r, &g, &b, &a );
    (void)a;
    CGContextSetRGBFillColor( c->ctx, r, g, b, 1.0 );
}

/* CoreText 需要 CGColorRef；显式按位图上下文的 DeviceRGB 色空间创建。 */
static CGColorRef slc_text_color( SlrGdiCanvas* c, int rgba )
{
    CGFloat comps[4];
    CGFloat a;
    slc_split( rgba, &comps[0], &comps[1], &comps[2], &a );
    comps[3] = 1.0;
    (void)a;
    return CGColorCreate( c->color_space, comps );
}

static SlrGdiCanvas* slc_get( int64_t handle )
{
    SlrGdiCanvas* c = (SlrGdiCanvas*)(intptr_t)handle;
    if ( c == 0 || c->bits == 0 || c->ctx == 0 )
    {
        return 0;
    }
    return c;
}

/* 与 Windows 版同名语义：非黑像素 alpha 统一 255。 */
static void slc_apply_opaque( SlrGdiCanvas* c )
{
    int total = c->w * c->h;
    int i = 0;
    while ( i < total )
    {
        unsigned char* p = c->bits + i * 4;
        if ( p[0] != 0 || p[1] != 0 || p[2] != 0 )
        {
            p[3] = 255;
        }
        i += 1;
    }
}

/* 直接写 BGRA 像素块（无混合），用于 clear / FillRect / SetPixel。
 * 矩形半开区间 [x0,x1) × [y0,y1)，按画布边界裁剪。 */
static void slc_fill_raw( SlrGdiCanvas* c, int x0, int y0, int x1, int y1, int rgba )
{
    unsigned int v = (unsigned int)rgba;
    unsigned char b = (unsigned char)( v & 255 );
    unsigned char g = (unsigned char)( ( v >> 8 ) & 255 );
    unsigned char r = (unsigned char)( ( v >> 16 ) & 255 );
    unsigned char a = (unsigned char)( ( v >> 24 ) & 255 );
    int x, y;
    if ( x0 < 0 ) x0 = 0;
    if ( y0 < 0 ) y0 = 0;
    if ( x1 > c->w ) x1 = c->w;
    if ( y1 > c->h ) y1 = c->h;
    for ( y = y0; y < y1; y++ )
    {
        unsigned char* row = c->bits + (size_t)y * (size_t)c->w * 4;
        for ( x = x0; x < x1; x++ )
        {
            unsigned char* p = row + (size_t)x * 4;
            p[0] = b;
            p[1] = g;
            p[2] = r;
            p[3] = a;
        }
    }
}

/* style_info -> 线宽 / 虚线模板（与 GDI PS_* 视觉对齐的近似模板）。 */
static void slc_apply_pen( SlrGdiCanvas* c, int style_info, int rgba )
{
    int width = ( style_info >> 8 ) & 255;
    int style = style_info & 255;
    static const CGFloat dash_solid[1] = { 0 };
    static const CGFloat dash_dash[2] = { 6.0, 3.0 };
    static const CGFloat dash_dot[2] = { 1.0, 3.0 };
    static const CGFloat dash_dashdot[4] = { 6.0, 3.0, 1.0, 3.0 };
    static const CGFloat dash_dashdotdot[6] = { 6.0, 3.0, 1.0, 3.0, 1.0, 3.0 };
    const CGFloat* pat = dash_solid;
    size_t pat_count = 0;
    if ( width < 1 ) width = 1;
    if ( width > 32 ) width = 32;
    /* GDI 硬限制：非实线装饰笔宽度必须为 1。 */
    if ( style != 0 ) width = 1;
    switch ( style )
    {
        case 1: pat = dash_dash; pat_count = 2; break;
        case 2: pat = dash_dot; pat_count = 2; break;
        case 3: pat = dash_dashdot; pat_count = 4; break;
        case 4: pat = dash_dashdotdot; pat_count = 6; break;
        default: pat_count = 0; break;
    }
    slc_set_stroke( c, rgba );
    CGContextSetLineWidth( c->ctx, (CGFloat)width );
    CGContextSetLineCap( c->ctx, kCGLineCapButt );
    CGContextSetLineJoin( c->ctx, kCGLineJoinMiter );
    CGContextSetLineDash( c->ctx, 0.0, pat, pat_count );
}

/* 线段像素中心对齐：本画布为整数像素 Top-Down 坐标系，CG 的 1px 描边
 * 以路径坐标为边界分布像素，整数坐标会落到两像素行之间，非抗锯齿
 * 光栅约定整体偏到上/左一行（与 Win GDI 断言的整数命中点不符）。
 * 统一 +0.5 后，宽 1 实线精确覆盖整数坐标所在像素行/列；宽笔（如 7）
 * 的覆盖带为 [y+0.5-w/2, y+0.5+w/2)，恰好满足 GDI 宽线行带契约。 */
static void slc_move_line( CGContextRef ctx, float x0, float y0, float x1, float y1,
                           int width )
{
    CGFloat off = 0.5;
    (void)width;
    CGContextBeginPath( ctx );
    CGContextMoveToPoint( ctx, (CGFloat)x0 + off, (CGFloat)y0 + off );
    CGContextAddLineToPoint( ctx, (CGFloat)x1 + off, (CGFloat)y1 + off );
    CGContextStrokePath( ctx );
}

/* ===================================================================== */
/* 生命周期 / 像素                                                         */
/* ===================================================================== */

SLR_API int64_t slr_gdi_create( int w, int h )
{
    SlrGdiCanvas* c;
    size_t row_bytes;
    if ( w <= 0 || h <= 0 || w > 8192 || h > 8192 )
    {
        return 0;
    }
    c = (SlrGdiCanvas*)calloc( 1, sizeof( SlrGdiCanvas ) );
    if ( c == 0 )
    {
        return 0;
    }
    c->w = w;
    c->h = h;
    row_bytes = (size_t)w * 4;
    c->bits = (unsigned char*)calloc( (size_t)h, row_bytes );
    if ( c->bits == 0 )
    {
        free( c );
        return 0;
    }
    c->color_space = CGColorSpaceCreateDeviceRGB();
    /* BGRA 小端 + premultipliedFirst：内存布局 B,G,R,A，与 Win DIB 相同。
     * 绘制色全部不透明，预乘值即原值。 */
    c->ctx = CGBitmapContextCreate( c->bits, (size_t)w, (size_t)h, 8, row_bytes,
        c->color_space,
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little );
    if ( c->ctx == 0 )
    {
        CGColorSpaceRelease( c->color_space );
        free( c->bits );
        free( c );
        return 0;
    }
    /* 翻转到 top-down 用户坐标（调用方与 GDI 一样 y 向下）。 */
    CGContextTranslateCTM( c->ctx, 0.0, (CGFloat)h );
    CGContextScaleCTM( c->ctx, 1.0, -1.0 );
    CGContextSetShouldAntialias( c->ctx, false );
    CGContextSetInterpolationQuality( c->ctx, kCGInterpolationNone );
    /* 初始全透明（与 Windows 版 create 末尾 clear(0) 一致）。 */
    memset( c->bits, 0, row_bytes * (size_t)h );
    return (int64_t)(intptr_t)c;
}

SLR_API int slr_gdi_destroy( int64_t handle )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    CGContextRelease( c->ctx );
    CGColorSpaceRelease( c->color_space );
    free( c->bits );
    free( c );
    return 1;
}

SLR_API int slr_gdi_size( int64_t handle, int* w, int* h )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 || w == 0 || h == 0 )
    {
        return 0;
    }
    *w = c->w;
    *h = c->h;
    return 1;
}

SLR_API int64_t slr_gdi_bits( int64_t handle )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    return (int64_t)(intptr_t)c->bits;
}

SLR_API int slr_gdi_clear( int64_t handle, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    /* clear 原样写入（含 alpha），不走 apply_opaque。 */
    slc_fill_raw( c, 0, 0, c->w, c->h, rgba );
    return 1;
}

SLR_API int slr_gdi_set_pixel( int64_t handle, int x, int y, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    unsigned int v;
    unsigned char* p;
    if ( c == 0 || x < 0 || y < 0 || x >= c->w || y >= c->h )
    {
        return 0;
    }
    v = (unsigned int)rgba;
    p = c->bits + ( (size_t)y * (size_t)c->w + (size_t)x ) * 4;
    p[0] = (unsigned char)( v & 255 );
    p[1] = (unsigned char)( ( v >> 8 ) & 255 );
    p[2] = (unsigned char)( ( v >> 16 ) & 255 );
    p[3] = (unsigned char)( ( v >> 24 ) & 255 );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_get_pixel( int64_t handle, int x, int y )
{
    SlrGdiCanvas* c = slc_get( handle );
    unsigned char* p;
    if ( c == 0 || x < 0 || y < 0 || x >= c->w || y >= c->h )
    {
        return -1;
    }
    p = c->bits + ( (size_t)y * (size_t)c->w + (size_t)x ) * 4; /* B,G,R,A */
    return ( (int)p[3] << 24 ) | ( (int)p[2] << 16 ) | ( (int)p[1] << 8 ) | (int)p[0];
}

/* ===================================================================== */
/* 图元                                                                   */
/* ===================================================================== */

SLR_API int slr_gdi_line( int64_t handle, int x0, int y0, int x1, int y1, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    slc_set_stroke( c, rgba );
    CGContextSetLineWidth( c->ctx, 1.0 );
    CGContextSetLineDash( c->ctx, 0.0, 0, 0 );
    slc_move_line( c->ctx, (float)x0, (float)y0, (float)x1, (float)y1, 1 );
    slc_apply_opaque( c );
    return 1;
}

/* 矩形描边：手工四边，严格对齐 GDI Rectangle 的 [x0,x1)×[y0,y1) 边界
 * （顶/左在给定坐标，底/右落在 x1-1/y1-1）。 */
SLR_API int slr_gdi_rect( int64_t handle, int x0, int y0, int x1, int y1, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    slc_fill_raw( c, x0, y0, x1, y0 + 1, rgba );          /* 顶 */
    slc_fill_raw( c, x0, y1 - 1, x1, y1, rgba );        /* 底 */
    slc_fill_raw( c, x0, y0, x0 + 1, y1, rgba );         /* 左 */
    slc_fill_raw( c, x1 - 1, y0, x1, y1, rgba );         /* 右 */
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_fill_rect( int64_t handle, int x0, int y0, int x1, int y1, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 )
    {
        return 0;
    }
    /* GDI FillRect 实心笔直接覆盖（无 alpha 混合），与 slc_fill_raw 一致。 */
    slc_fill_raw( c, x0, y0, x1, y1, rgba );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_ellipse( int64_t handle, int x0, int y0, int x1, int y1, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    CGRect rc;
    if ( c == 0 )
    {
        return 0;
    }
    rc = CGRectMake( (CGFloat)x0 + 0.5, (CGFloat)y0 + 0.5,
                     (CGFloat)( x1 - x0 ) - 1.0, (CGFloat)( y1 - y0 ) - 1.0 );
    slc_set_stroke( c, rgba );
    CGContextSetLineWidth( c->ctx, 1.0 );
    CGContextSetLineDash( c->ctx, 0.0, 0, 0 );
    CGContextBeginPath( c->ctx );
    CGContextAddEllipseInRect( c->ctx, rc );
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_fill_ellipse( int64_t handle, int x0, int y0, int x1, int y1, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    CGRect rc;
    if ( c == 0 )
    {
        return 0;
    }
    /* GDI Ellipse 填充区为开区间边界内；内缩 0.5 避免边缘越界点亮。 */
    rc = CGRectMake( (CGFloat)x0 + 0.5, (CGFloat)y0 + 0.5,
                     (CGFloat)( x1 - x0 ) - 1.0, (CGFloat)( y1 - y0 ) - 1.0 );
    slc_set_fill( c, rgba );
    CGContextBeginPath( c->ctx );
    CGContextAddEllipseInRect( c->ctx, rc );
    CGContextFillPath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_polygon( int64_t handle, const float* points, int count,
                             int stroke, int fill )
{
    SlrGdiCanvas* c = slc_get( handle );
    int i;
    if ( c == 0 || points == 0 || count < 3 || count > 4096 )
    {
        return 0;
    }
    CGContextBeginPath( c->ctx );
    CGContextMoveToPoint( c->ctx, (CGFloat)points[0], (CGFloat)points[1] );
    for ( i = 1; i < count; i++ )
    {
        CGContextAddLineToPoint( c->ctx,
            (CGFloat)points[i * 2], (CGFloat)points[i * 2 + 1] );
    }
    CGContextClosePath( c->ctx );
    /* 先填充；stroke 为显式色时再描边，与 GDI Polygon 一致。 */
    slc_set_fill( c, fill );
    CGContextFillPath( c->ctx );
    slc_set_stroke( c, stroke );
    CGContextSetLineWidth( c->ctx, 1.0 );
    CGContextSetLineDash( c->ctx, 0.0, 0, 0 );
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_blit( int64_t dst, int64_t src, int x, int y )
{
    SlrGdiCanvas* d = slc_get( dst );
    SlrGdiCanvas* s = slc_get( src );
    int row;
    int copy_w = s->w;
    int copy_h = s->h;
    int sx = 0;
    int sy = 0;
    int dx = x;
    int dy = y;
    if ( d == 0 || s == 0 )
    {
        return 0;
    }
    /* 裁剪到目标画布（SRCCOPY 原样拷贝 BGRA，含 alpha）。 */
    if ( dx < 0 ) { sx = -dx; copy_w += dx; dx = 0; }
    if ( dy < 0 ) { sy = -dy; copy_h += dy; dy = 0; }
    if ( dx + copy_w > d->w ) copy_w = d->w - dx;
    if ( dy + copy_h > d->h ) copy_h = d->h - dy;
    if ( copy_w <= 0 || copy_h <= 0 || sx < 0 || sy < 0 ||
         sx + copy_w > s->w || sy + copy_h > s->h )
    {
        return 0;
    }
    for ( row = 0; row < copy_h; row++ )
    {
        unsigned char* dp = d->bits + ( (size_t)( dy + row ) * d->w + dx ) * 4;
        const unsigned char* sp = s->bits + ( (size_t)( sy + row ) * s->w + sx ) * 4;
        memcpy( dp, sp, (size_t)copy_w * 4 );
    }
    slc_apply_opaque( d );
    return 1;
}

SLR_API int slr_gdi_text( int64_t handle, const char* utf8, int x, int y,
                          int height, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    CFStringRef cf_text;
    CTFontRef font;
    CGColorRef col;
    CFDictionaryRef attrs;
    CFAttributedStringRef attr_str;
    CTLineRef line;
    const void* attr_keys[2];
    const void* attr_vals[2];
    if ( c == 0 || utf8 == 0 || height < 4 || height > 512 )
    {
        return 0;
    }
    cf_text = CFStringCreateWithBytes( kCFAllocatorDefault,
        (const UInt8*)utf8, (CFIndex)strlen( utf8 ),
        kCFStringEncodingUTF8, false );
    if ( cf_text == 0 )
    {
        return 0;
    }
    font = CTFontCreateWithName( CFSTR( "Helvetica" ), (CGFloat)height, 0 );
    col = slc_text_color( c, rgba );
    attr_keys[0] = kCTFontAttributeName;
    attr_vals[0] = font;
    attr_keys[1] = kCTForegroundColorAttributeName;
    attr_vals[1] = col;
    attrs = CFDictionaryCreate( kCFAllocatorDefault,
        attr_keys, attr_vals, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks );
    attr_str = CFAttributedStringCreate( kCFAllocatorDefault, cf_text, attrs );
    line = CTLineCreateWithAttributedString( attr_str );

    /* CTM 已翻转为 y-down；CoreText 字形按 y-up 设计，文本局部再翻一次，
     * 把基线放在 y+height 附近，使文字顶边约等于调用方给定的 y。 */
    CGContextSaveGState( c->ctx );
    CGContextTranslateCTM( c->ctx, (CGFloat)x, (CGFloat)( y + height ) );
    CGContextScaleCTM( c->ctx, 1.0, -1.0 );
    CGContextSetTextPosition( c->ctx, 0.0, 0.0 );
    CTLineDraw( line, c->ctx );
    CGContextRestoreGState( c->ctx );

    CFRelease( line );
    CFRelease( attr_str );
    CFRelease( attrs );
    CGColorRelease( col );
    CFRelease( font );
    CFRelease( cf_text );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_to_rgba( int64_t handle, int64_t dst_ptr )
{
    SlrGdiCanvas* c = slc_get( handle );
    unsigned char* dst;
    int total;
    int i;
    if ( c == 0 || dst_ptr == 0 )
    {
        return 0;
    }
    dst = (unsigned char*)(intptr_t)dst_ptr;
    total = c->w * c->h;
    for ( i = 0; i < total; i++ )
    {
        unsigned char* src = c->bits + i * 4;   /* B,G,R,A */
        dst[i * 4]     = src[2];                /* R */
        dst[i * 4 + 1] = src[1];                /* G */
        dst[i * 4 + 2] = src[0];                /* B */
        dst[i * 4 + 3] = src[3];                /* A */
    }
    return 1;
}

/* GDI 纹理通道依赖完整 RHI（slr_texture_create_rgba），最小 GDI 库暂不
 * 提供；P1b 编入 sl_render.c + RHI 后由真实实现覆盖。 */
SLR_API int64_t slr_gdi_create_texture( int64_t handle )
{
    (void)handle;
    return 0;
}

SLR_API int slr_gdi_update_texture( int64_t handle, int64_t tex )
{
    (void)handle;
    (void)tex;
    return 0;
}

/* ===================================================================== */
/* v5.1 基础图元（虚线/折线/贝塞尔/圆弧/批量点）                            */
/* ===================================================================== */

SLR_API int slr_gdi_line_ex( int64_t handle, const float* coords,
                             int style_info, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    if ( c == 0 || coords == 0 )
    {
        return 0;
    }
    slc_apply_pen( c, style_info, rgba );
    {
        int width = ( style_info >> 8 ) & 255;
        if ( width < 1 ) width = 1;
        if ( width > 32 ) width = 32;
        if ( ( style_info & 255 ) != 0 ) width = 1;
        slc_move_line( c->ctx, coords[0], coords[1], coords[2], coords[3], width );
    }
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_polyline( int64_t handle, const float* points, int count,
                              int style_info, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    int i;
    if ( c == 0 || points == 0 || count < 2 || count > 4096 )
    {
        return 0;
    }
    slc_apply_pen( c, style_info, rgba );
    /* 顶点统一 +0.5 像素中心对齐（见 slc_move_line 注释），保证首末
     * 顶点与整数坐标中点按 GDI 约定落像素。 */
    CGContextBeginPath( c->ctx );
    CGContextMoveToPoint( c->ctx, (CGFloat)points[0] + 0.5, (CGFloat)points[1] + 0.5 );
    for ( i = 1; i < count; i++ )
    {
        CGContextAddLineToPoint( c->ctx,
            (CGFloat)points[i * 2] + 0.5, (CGFloat)points[i * 2 + 1] + 0.5 );
    }
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_poly_closed( int64_t handle, const float* points, int count,
                                 int style_info, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    int i;
    if ( c == 0 || points == 0 || count < 2 || count > 4096 )
    {
        return 0;
    }
    slc_apply_pen( c, style_info, rgba );
    CGContextBeginPath( c->ctx );
    CGContextMoveToPoint( c->ctx, (CGFloat)points[0] + 0.5, (CGFloat)points[1] + 0.5 );
    for ( i = 1; i < count; i++ )
    {
        CGContextAddLineToPoint( c->ctx,
            (CGFloat)points[i * 2] + 0.5, (CGFloat)points[i * 2 + 1] + 0.5 );
    }
    CGContextClosePath( c->ctx );
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_bezier( int64_t handle, const float* points, int count, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    int base;
    if ( c == 0 || points == 0 || count < 4 || count > 4096 || ( ( count - 1 ) % 3 ) != 0 )
    {
        return 0;
    }
    slc_set_stroke( c, rgba );
    CGContextSetLineWidth( c->ctx, 1.0 );
    CGContextSetLineDash( c->ctx, 0.0, 0, 0 );
    CGContextBeginPath( c->ctx );
    CGContextMoveToPoint( c->ctx, (CGFloat)points[0] + 0.5, (CGFloat)points[1] + 0.5 );
    for ( base = 1; base + 2 < count; base += 3 )
    {
        CGContextAddCurveToPoint( c->ctx,
            (CGFloat)points[base * 2] + 0.5, (CGFloat)points[base * 2 + 1] + 0.5,
            (CGFloat)points[( base + 1 ) * 2] + 0.5, (CGFloat)points[( base + 1 ) * 2 + 1] + 0.5,
            (CGFloat)points[( base + 2 ) * 2] + 0.5, (CGFloat)points[( base + 2 ) * 2 + 1] + 0.5 );
    }
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_arc( int64_t handle, const float* coords, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    float cx, cy, rx, ry;
    float a0, a1, sweep;
    const float PI2 = 6.28318530718f;
    int seg, i;
    if ( c == 0 || coords == 0 )
    {
        return 0;
    }
    /* coords = [bbox x0,y0,x1,y1, 射线起点 sx,sy, 射线终点 ex,ey] */
    cx = ( coords[0] + coords[2] ) * 0.5f;
    cy = ( coords[1] + coords[3] ) * 0.5f;
    rx = ( coords[2] - coords[0] ) * 0.5f;
    ry = ( coords[3] - coords[1] ) * 0.5f;
    if ( rx <= 0.0f || ry <= 0.0f )
    {
        return 0;
    }
    /* 椭圆角：把射线方向按半径归一后求 atan2（y-down 用户系，角度递增
     * 即屏幕顺时针，与 Win32 SetArcDirection(AD_CLOCKWISE) 一致）。 */
    a0 = atan2f( ( coords[5] - cy ) / ry, ( coords[4] - cx ) / rx );
    a1 = atan2f( ( coords[7] - cy ) / ry, ( coords[6] - cx ) / rx );
    /* 沿递增方向从 a0 到 a1；终点角数值更小时越过 ±π 断开处补 2π。 */
    if ( a1 < a0 )
    {
        a1 += PI2;
    }
    sweep = a1 - a0;
    /* 直接在像素空间把椭圆弧展平为 1px 折线：不能用 ScaleCTM(rx,ry)
     * + AddArc(半径1)——线宽会随 CTM 被放大 rx 倍，渲成粗环并污染
     * 内/外半径带。每段弦长 ≤1.5 像素保证平滑。 */
    seg = (int)ceilf( sweep * fmaxf( rx, ry ) / 1.5f );
    if ( seg < 2 ) seg = 2;
    if ( seg > 1024 ) seg = 1024;
    slc_set_stroke( c, rgba );
    CGContextSetLineWidth( c->ctx, 1.0 );
    CGContextSetLineCap( c->ctx, kCGLineCapButt );
    CGContextSetLineDash( c->ctx, 0.0, 0, 0 );
    CGContextBeginPath( c->ctx );
    for ( i = 0; i <= seg; i++ )
    {
        float t = a0 + sweep * ( (float)i / (float)seg );
        float px = cx + cosf( t ) * rx + 0.5f;
        float py = cy + sinf( t ) * ry + 0.5f;
        if ( i == 0 )
        {
            CGContextMoveToPoint( c->ctx, (CGFloat)px, (CGFloat)py );
        }
        else
        {
            CGContextAddLineToPoint( c->ctx, (CGFloat)px, (CGFloat)py );
        }
    }
    CGContextStrokePath( c->ctx );
    slc_apply_opaque( c );
    return 1;
}

SLR_API int slr_gdi_points( int64_t handle, const float* points, int count, int rgba )
{
    SlrGdiCanvas* c = slc_get( handle );
    unsigned int v = (unsigned int)rgba;
    unsigned char b = (unsigned char)( v & 255 );
    unsigned char g = (unsigned char)( ( v >> 8 ) & 255 );
    unsigned char r = (unsigned char)( ( v >> 16 ) & 255 );
    int i;
    if ( c == 0 || points == 0 || count < 1 || count > 65536 )
    {
        return 0;
    }
    for ( i = 0; i < count; i++ )
    {
        int x = (int)points[i * 2];
        int y = (int)points[i * 2 + 1];
        unsigned char* p;
        if ( x < 0 || y < 0 || x >= c->w || y >= c->h )
        {
            continue;
        }
        p = c->bits + ( (size_t)y * (size_t)c->w + (size_t)x ) * 4;
        p[0] = b;
        p[1] = g;
        p[2] = r;
        p[3] = 255;
    }
    slc_apply_opaque( c );
    return 1;
}

#endif /* __APPLE__ */
