# =========================================================================
# Stats/Stats.sl —— 描述统计与分布（R base 同语义，纯 SL，零原生依赖）
#
# 用法见 doc/02-Usage.md §3；实现说明见 doc/01-Design.md §5.1。
# 语义对齐 R base：
#   - 标准差/方差 = 样本（n-1 分母）；空列表返回 0
#   - quantile = R type-7 线性插值（quantile(x, probs, type=7)）
#   - correlation = Pearson 积矩相关
#   - order = R order（排序索引）；hist = Sturges 分箱（bins<=0 时 k=⌈log2 n⌉+1）
# =========================================================================

import Core;
import Std;
import Math;

namespace StatsPlot
{
    public class Stats
    {
        # ── 向量归一 ───────────────────────────────────────
        public static List<Float32> toFloats( List<Int32> v )
        {
            List<Float32> r = List<Float32>()
            Int32 n = v.length
            Int32 i = 0
            while i < n
            {
                r.add( SystemConvertFloat32( v._getItem_( i ) ) )
                i = i + 1
            }
            ret r
        }

        # ── 基础统计：算法统一在 MathStatsF（Math 库，drawing/DrawChart 共用）──
        public static Float32 sum( List<Float32> v )
        {
            ret MathStatsF.sum( v )
        }

        public static Float32 mean( List<Float32> v )
        {
            ret MathStatsF.mean( v )
        }

        public static Float32 minValue( List<Float32> v )
        {
            ret MathStatsF.minValue( v )
        }

        public static Float32 maxValue( List<Float32> v )
        {
            ret MathStatsF.maxValue( v )
        }

        public static List<Float32> sorted( List<Float32> v )
        {
            ret MathStatsF.sorted( v )
        }

        public static Float32 quantile( List<Float32> v, Float32 p )
        {
            ret MathStatsF.quantile( v, p, false )
        }

        public static List<Float32> quantiles( List<Float32> v, List<Float32> ps )
        {
            ret MathStatsF.quantiles( v, ps )
        }

        public static Float32 median( List<Float32> v )
        {
            ret MathStatsF.median( v )
        }

        # ── 方差 / 标准差（样本，n-1）────────────────────────
        public static Float32 variance( List<Float32> v )
        {
            ret MathStatsF.variance( v )
        }

        public static Float32 sd( List<Float32> v )
        {
            ret MathStatsF.sd( v )
        }

        # ── 协方差 / Pearson 相关 ──────────────────────────
        public static Float32 covariance( List<Float32> x, List<Float32> y )
        {
            ret MathStatsF.covariance( x, y )
        }

        public static Float32 correlation( List<Float32> x, List<Float32> y )
        {
            ret MathStatsF.correlation( x, y )
        }

        # ── 排序索引（R order）─────────────────────────────
        public static List<Int32> order( List<Float32> v, bool desc )
        {
            ret MathStatsF.order( v, desc )
        }

        # ── 频数表（R table；键升序）────────────────────────
        public static DataFrame table( List<Float32> v )
        {
            Int32 n = v.length
            List<Float32> keys = List<Float32>()
            List<Float32> counts = List<Float32>()
            Int32 i = 0
            while i < n
            {
                Float32 val = v._getItem_( i )
                Int32 hit = -1
                Int32 ki = 0
                while ki < keys.length
                {
                    if keys._getItem_( ki ) == val
                    {
                        hit = ki
                    }
                    ki = ki + 1
                }
                if hit >= 0
                {
                    counts._setItem_( hit, counts._getItem_( hit ) + 1.0f )
                }
                else
                {
                    keys.add( val )
                    counts.add( 1.0f )
                }
                i = i + 1
            }
            # R table 按键升序：简单插入排序（key 列与 count 列同步交换）
            Int32 m = keys.length
            i = 0
            while i < m
            {
                Int32 j = 0
                while j < m - i - 1
                {
                    if keys._getItem_( j ) > keys._getItem_( j + 1 )
                    {
                        Float32 tk = keys._getItem_( j )
                        keys._setItem_( j, keys._getItem_( j + 1 ) )
                        keys._setItem_( j + 1, tk )
                        Float32 tc = counts._getItem_( j )
                        counts._setItem_( j, counts._getItem_( j + 1 ) )
                        counts._setItem_( j + 1, tc )
                    }
                    j = j + 1
                }
                i = i + 1
            }
            List<string> names = List<string>()
            names.add( "value" )
            names.add( "count" )
            List<List<Float32>> cols = List<List<Float32>>()
            cols.add( keys )
            cols.add( counts )
            ret DataFrame.fromColumns( names, cols )
        }

        # ── 直方图分箱（R hist；bins<=0 → Sturges k=⌈log2 n⌉+1，上限 40）──
        public static List<Float32> histBreaks( List<Float32> v, Int32 bins )
        {
            ret MathStatsF.histBreaksEx( v, bins, 40, 1 )
        }

        public static List<Int32> histCounts( List<Float32> v, Int32 bins )
        {
            ret MathStatsF.histCountsEx( v, bins, 40, 1 )
        }
    }
}