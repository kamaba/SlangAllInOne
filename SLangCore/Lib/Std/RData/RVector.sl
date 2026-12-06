# =========================================================================
# Std/RData/RVector.sl —— R 风格数值向量（统计数据结构地基）
#
# 定位：给统计数据/预测数据提供统一的数值序列载体，带名称与 NA（缺失）
# 语义；供 RTable / RTimeSeries / RForecast 复用，供 GameEngine 映射成图表。
# 纯 SL，零原生依赖。约定：NA 位置的值读出来为 0，但 isNA() 可判别。
# =========================================================================

public class RData.RVector
{
    List<Float32> _values = null
    List<string> _names = null
    List<Int32> _na = null

    public static RVector create( List<Float32> values )
    {
        RVector r = new()
        r._values = values
        r._na = List<Int32>()
        Int32 i = 0
        while i < values.length
        {
            r._na.add( 0 )
            i = i + 1
        }
        ret r
    }

    public static RVector createNamed( List<Float32> values, List<string> names )
    {
        RVector r = RVector.create( values )
        r._names = names
        ret r
    }

    public static RVector fromCsvColumn( string csvText, string columnName )
    {
        BaseCsv csv = BaseCsv.parse( csvText )
        Int32 col = csv.table.getColumnIndex( columnName )
        List<Float32> vals = List<Float32>()
        List<string> names = List<string>()
        Int32 row = 0
        while row < csv.rowCount
        {
            vals.add( SystemConvertFloat32( csv.table.getFloatByName( row, columnName, 0.0f ) ) )
            names.add( csv.table.getStr( row, col ) )
            row = row + 1
        }
        ret RVector.createNamed( vals, names )
    }

    public Int32 length()
    {
        if this._values == null { ret 0 }
        ret this._values.length
    }

    public Float32 at( Int32 index )
    {
        if this._values == null { ret 0.0f }
        if index < 0 || index >= this._values.length { ret 0.0f }
        if this.isNA( index ) { ret 0.0f }
        ret this._values._getItem_( index )
    }

    public bool isNA( Int32 index )
    {
        if this._na == null { ret false }
        if index < 0 || index >= this._na.length { ret true }
        ret this._na._getItem_( index ) != 0
    }

    public void setNA( Int32 index, bool on )
    {
        if this._na == null { ret }
        if index < 0 || index >= this._na.length { ret }
        if on { this._na._setItem_( index, 1 ) }
        else { this._na._setItem_( index, 0 ) }
    }

    public Int32 countNA()
    {
        Int32 n = 0
        Int32 i = 0
        while i < this.length()
        {
            if this.isNA( i ) { n = n + 1 }
            i = i + 1
        }
        ret n
    }

    public string nameAt( Int32 index )
    {
        if this._names == null { ret "" }
        if index < 0 || index >= this._names.length { ret "" }
        ret this._names._getItem_( index )
    }

    public bool hasNames()
    {
        ret this._names != null
    }

    public get inline List<Float32> values()
    {
       ret this._values
    }

    public RVector slice( Int32 from, Int32 count )
    {
        List<Float32> res = List<Float32>()
        Int32 i = from
        Int32 end = from + count
        if end > this.length() { end = this.length() }
        while i < end
        {
            res.add( this.at( i ) )
            i = i + 1
        }
        ret RVector.create( res )
    }

    public RVector diff()
    {
        List<Float32> res = List<Float32>()
        Int32 i = 1
        while i < this.length()
        {
            res.add( this.at( i ) - this.at( i - 1 ) )
            i = i + 1
        }
        ret RVector.create( res )
    }

    public Float32 sum()
    {
        Float32 r = 0.0f
        Int32 i = 0
        while i < this.length()
        {
            if !this.isNA( i ) { r = r + this.at( i ) }
            i = i + 1
        }
        ret r
    }

    public Float32 mean()
    {
        Int32 n = this.length() - this.countNA()
        if n <= 0 { ret 0.0f }
        ret this.sum() / SystemConvertFloat32( n )
    }

    public Float32 minValue()
    {
        Int32 n = this.length()
        if n <= 0 { ret 0.0f }
        Float32 r = this.at( 0 )
        Int32 i = 1
        while i < n
        {
            if !this.isNA( i )
            {
                Float32 v = this.at( i )
                if v < r { r = v }
            }
            i = i + 1
        }
        ret r
    }

    public Float32 maxValue()
    {
        Int32 n = this.length()
        if n <= 0 { ret 0.0f }
        Float32 r = this.at( 0 )
        Int32 i = 1
        while i < n
        {
            if !this.isNA( i )
            {
                Float32 v = this.at( i )
                if v > r { r = v }
            }
            i = i + 1
        }
        ret r
    }

    # ---- r5 新增：CSV 快进快出（doc/27 §4.1）----
    #R 的 c() 文本通道："1,2,3.5" 直转数值向量
    #为什么添加：旧版只有按列名取的 fromCsvColumn，缺整行文本直入的轻量构造
    public static RVector ofCsv( string text )
    {
        List<Float32> vals = List<Float32>()
        if text == null || text.length == 0 { ret RVector.create( vals ) }
        BaseCsv csv = BaseCsv.parseNoHeader( text )
        Int32 c = 0
        while c < csv.columnCount
        {
            vals.add( SystemConvertFloat32( csv.table.getFloat( 0, c, 0.0f ) ) )
            c = c + 1
        }
        ret RVector.create( vals )
    }

    #单行 CSV 导出（NA 输出空字段，配合 ofCsv roundtrip）
    public string toCsvText()
    {
        string res = ""
        Int32 i = 0
        while i < this.length()
        {
            if i > 0 { res = res + "," }
            if !this.isNA( i )
            {
                res = res + SystemConvertString( this.at( i ) )
            }
            i = i + 1
        }
        ret res
    }

    # ---- r5 新增：R 式取段与统计量 ----
    #取头 n 个（保留 names 镜像；slice 原语义不动）
    public RVector head( Int32 n )
    {
        RVector r = this.slice( 0, n )
        r._takeNamesFrom( this, 0 )
        ret r
    }

    #取尾 n 个（起点自动钳 0）
    public RVector tail( Int32 n )
    {
        Int32 start = this.length() - n
        if start < 0 { start = 0 }
        RVector r = this.slice( start, n )
        r._takeNamesFrom( this, start )
        ret r
    }

    #样本方差（分母 n-1，R 语义；非 NA 数目 < 2 返回 0）
    public Float32 variance()
    {
        Int32 n = this.length() - this.countNA()
        if n < 2 { ret 0.0f }
        Float32 m = this.mean()
        Float32 acc = 0.0f
        Int32 i = 0
        while i < this.length()
        {
            if !this.isNA( i )
            {
                Float32 d = this.at( i ) - m
                acc = acc + d * d
            }
            i = i + 1
        }
        ret acc / SystemConvertFloat32( n - 1 )
    }

    #样本标准差 = sqrt(样本方差)（R 语义）
    public Float32 sd()
    {
        ret RVector._sqrtF( this.variance() )
    }

    #中位数（非 NA 排序后：奇取正中，偶取中间两数均值）
    public Float32 median()
    {
        List<Float32> kept = List<Float32>()
        Int32 i = 0
        while i < this.length()
        {
            if !this.isNA( i )
            {
                kept.add( this.at( i ) )
            }
            i = i + 1
        }
        if kept.length == 0 { ret 0.0f }
        List<Float32> sorted = RVector._sortF( kept )
        Int32 n = sorted.length
        Int32 mid = n / 2
        if mid + mid == n
        {
            ret ( sorted._getItem_( mid - 1 ) + sorted._getItem_( mid ) ) * 0.5f
        }
        ret sorted._getItem_( mid )
    }

    #head/tail 保名：按起点从源向量截取 names 镜像
    void _takeNamesFrom( RVector src, Int32 from )
    {
        if src._names == null { ret }
        List<string> ns = List<string>()
        Int32 i = 0
        while i < this.length()
        {
            Int32 j = from + i
            if j >= 0 && j < src._names.length
            {
                ns.add( src._names._getItem_( j ) )
            }
            else
            {
                ns.add( "" )
            }
            i = i + 1
        }
        this._names = ns
    }

    #升序拷贝（median 用；类内实现避免 Std -> Math 反向依赖，Color.sl 同款先例）
    static List<Float32> _sortF( List<Float32> src )
    {
        List<Float32> res = List<Float32>()
        Int32 i = 0
        while i < src.length
        {
            res.add( src._getItem_( i ) )
            i = i + 1
        }
        Int32 j = 1
        while j < res.length
        {
            Float32 key = res._getItem_( j )
            Int32 k = j - 1
            while k >= 0 && res._getItem_( k ) > key
            {
                res._setItem_( k + 1, res._getItem_( k ) )
                k = k - 1
            }
            res._setItem_( k + 1, key )
            j = j + 1
        }
        ret res
    }

    #牛顿迭代开方（sd 用；为什么类内实现：Std 不可引用 Math.Mathf.sqrt —— 反向依赖被 Color.sl 禁止）
    static Float32 _sqrtF( Float32 x )
    {
        if x <= 0.0f { ret 0.0f }
        Float32 g = x
        Int32 it = 0
        while it < 24
        {
            g = ( g + x / g ) * 0.5f
            it = it + 1
        }
        ret g
    }
}
