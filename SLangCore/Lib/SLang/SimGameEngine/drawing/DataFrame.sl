# =========================================================================
# Stats/DataFrame.sl —— 列式数据表（R data.frame 等价物）+ 分组聚合
#
# 用法见 doc/02-Usage.md §2；实现说明见 doc/01-Design.md §5.2/§5.3。
# v0.1 约束：全部数值列（Float32）；分组键必为数值列；
#            CSV 首行表头、分隔符单字符、缺行丢弃。
# v0.2 扩展：pandas 性能优化篇方法族（runoob pandas/pandas-optimization）——
#            向量化 mutate / apply·applyMap 族（applyColumn/applyColumnValues/
#            applyMap/applyMapWith）/ 索引快查 locIndex·locRow / 条件赋值
#            setValue·setWhere（免链式赋值陷阱，配 copy）/ 分块加载 fromCsvRange /
#            键合并 merge（inner/left/right/outer）/ category 编码 codesOf·levelsOf。
#            数值 dtype 降级（int64→int16）与 numba/Dask 属类型系统/运行时层，
#            全列 Float32 固定布局无对应物，不设接口。
# =========================================================================

import Core;
import Std;
import Math;

namespace StatsPlot
{
    public class DataFrame
    {
        List<string> _names = null
        List<List<Float32>> _cols = null

        # ── 构造工厂 ───────────────────────────────────────
        # 跨模块调用限制：嵌套泛型（List<List<Float32>>）参数在模块引用
        # 边界 IR 链接不可解析（IRCallNotFoundIrRuntime），本方法及 fromRows
        # 仅限模块内部使用（table/summary/summarise 等）；消费方列式构造走
        # create + addColumn，或直接 fromCsv。
        public static DataFrame fromColumns( List<string> names, List<List<Float32>> cols )
        {
            DataFrame d = DataFrame()
            d._names = names
            d._cols = cols
            ret d
        }

        # 空表构造（带列名），配合 addColumn（列式构造，跨模块可用）
        public static DataFrame create( List<string> names )
        {
            DataFrame d = DataFrame()
            d._names = names
            Int32 n = names.length
            Int32 i = 0
            while i < n
            {
                d._cols.add( List<Float32>() )
                i = i + 1
            }
            ret d
        }

        public void addColumn( string name, List<Float32> values )
        {
            this._names.add( name )
            this._cols.add( values )
        }

        # 按行构造：rows 每行一条 List<Float32>（长度须等于 names.length）
        public static DataFrame fromRows( List<string> names, List<List<Float32>> rows )
        {
            Int32 nc = names.length
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 c = 0
            while c < nc
            {
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < rows.length
                {
                    List<Float32> row = rows._getItem_( r )
                    if c < row.length
                    {
                        col.add( row._getItem_( c ) )
                    }
                    r = r + 1
                }
                cols.add( col )
                c = c + 1
            }
            ret DataFrame.fromColumns( names, cols )
        }

        # CSV 文本构造（R read.csv）：首行表头；分隔符单字符，默认逗号
        public static DataFrame fromCsv( string text )
        {
            ret DataFrame.fromCsv( text, "," )
        }

        public static DataFrame fromCsv( string text, string sep )
        {
            ret DataFrame.fromCsvRange( text, sep, 0, -1 )
        }

        # 分块加载（pandas pd.read_csv(chunksize=)：大数据集分窗解析，
        # 调用方循环取块——skipRows 每轮 += 块大小，直到返回 0 行）。
        # takeRows < 0 表示从 skipRows 取到末尾；缺行（列数不足被丢弃的行）
        # 不计入块行号
        public static DataFrame fromCsvRange( string text, Int32 skipRows, Int32 takeRows )
        {
            ret DataFrame.fromCsvRange( text, ",", skipRows, takeRows )
        }

        public static DataFrame fromCsvRange( string text, string sep, Int32 skipRows, Int32 takeRows )
        {
            Int32 sepCode = 44
            if sep != null && sep.length > 0
            {
                sepCode = SystemStringCharCodeAt( sep, 0 )
            }
            List<string> names = List<string>()
            List<List<Float32>> cols = List<List<Float32>>()
            List<Float32> cur = null
            Int32 len = 0
            if text != null
            {
                len = text.length
            }
            Int32 fieldStart = 0
            Int32 i = 0
            bool firstLineDone = false
            Int32 dataRowIdx = 0
            while i <= len
            {
                Int32 c = -1
                if i < len
                {
                    c = SystemStringCharCodeAt( text, i )
                }
                bool isEnd = ( i >= len )
                bool isNewline = ( c == 10 || c == 13 )   # \n / \r
                Int32 fieldEnd = i
                bool isFieldEnd = isEnd || isNewline || ( c == sepCode )
                if isFieldEnd
                {
                    string field = DataFrame._trimSlice( text, fieldStart, fieldEnd )
                    if !firstLineDone
                    {
                        names.add( field )
                    }
                    else
                    {
                        if cur == null
                        {
                            cur = List<Float32>()
                        }
                        if cur.length < names.length
                        {
                            cur.add( DataFrame._parseFloat( field ) )
                        }
                    }
                    fieldStart = i + 1
                }
                if isNewline && !isEnd
                {
                    if firstLineDone && cur != null && cur.length > 0 && cur.length >= names.length
                    {
                        if DataFrame._rowInRange( dataRowIdx, skipRows, takeRows )
                        {
                            cols.add( cur )
                        }
                        dataRowIdx = dataRowIdx + 1
                    }
                    if c == 13 && i + 1 < len
                    {
                        if SystemStringCharCodeAt( text, i + 1 ) == 10
                        {
                            i = i + 1   # 跳过 \r\n 的 \n
                        }
                    }
                    if !firstLineDone
                    {
                        firstLineDone = true
                    }
                    cur = null
                    fieldStart = i + 1
                }
                i = i + 1
            }
            # 收尾：无换行结尾的最后一行
            if firstLineDone && cur != null && cur.length > 0 && cur.length >= names.length
            {
                if DataFrame._rowInRange( dataRowIdx, skipRows, takeRows )
                {
                    cols.add( cur )
                }
            }
            # 上面的 cols 是按行收集的（一行一列），用 fromRows 转置回列式
            ret DataFrame.fromRows( names, cols )
        }

        # 字符串字段裁剪（去首尾空白）
        static string _trimSlice( string text, Int32 start, Int32 end )
        {
            if text == null
            {
                ret ""
            }
            Int32 len = text.length
            Int32 s = start
            Int32 e = end
            if s < 0 { s = 0 }
            if e > len { e = len }
            if e < s { e = s }
            while s < e
            {
                Int32 cc = SystemStringCharCodeAt( text, s )
                if cc > 32 { break }
                s = s + 1
            }
            while e > s
            {
                Int32 cc = SystemStringCharCodeAt( text, e - 1 )
                if cc > 32 { break }
                e = e - 1
            }
            ret text.slice( s, e )
        }

        # ASCII 十进制浮点解析（C 层转换的双保险，本模块自实现）
        static Float32 _parseFloat( string s )
        {
            if s == null
            {
                ret 0.0f
            }
            Int32 len = s.length
            Int32 i = 0
            bool neg = false
            while i < len
            {
                Int32 c = SystemStringCharCodeAt( s, i )
                if c == 45   # '-'
                {
                    neg = true
                }
                i = i + 1
            }
            Float32 v = 0.0f
            Float32 frac = 0.1f
            bool inFrac = false
            i = 0
            while i < len
            {
                Int32 c = SystemStringCharCodeAt( s, i )
                if c == 46   # '.'
                {
                    inFrac = true
                }
                if c >= 48 && c <= 57
                {
                    if !inFrac
                    {
                        v = v * 10.0f + SystemConvertFloat32( c - 48 )
                    }
                    else
                    {
                        v = v + SystemConvertFloat32( c - 48 ) * frac
                        frac = frac * 0.1f
                    }
                }
                i = i + 1
            }
            if neg
            {
                v = 0.0f - v
            }
            ret v
        }

        # ── 读取 ───────────────────────────────────────────
        public List<string> names()
        {
            ret this._names
        }

        public string nameAt( Int32 i )
        {
            if this._names != null && i >= 0 && i < this._names.length
            {
                ret this._names._getItem_( i )
            }
            ret ""
        }

        public Int32 rowCount()
        {
            if this._cols == null || this._cols.length == 0
            {
                ret 0
            }
            ret this._cols._getItem_( 0 ).length
        }

        public Int32 colCount()
        {
            if this._cols == null
            {
                ret 0
            }
            ret this._cols.length
        }

        public bool has( string name )
        {
            Int32 n = this._names.length
            Int32 i = 0
            while i < n
            {
                if this._names._getItem_( i ) == name
                {
                    ret true
                }
                i = i + 1
            }
            ret false
        }

        public Int32 columnIndex( string name )
        {
            Int32 n = this._names.length
            Int32 i = 0
            while i < n
            {
                if this._names._getItem_( i ) == name
                {
                    ret i
                }
                i = i + 1
            }
            ret -1
        }

        public List<Float32> column( string name )
        {
            Int32 ci = this.columnIndex( name )
            if ci < 0
            {
                ret null
            }
            ret this._cols._getItem_( ci )
        }

        public List<Float32> columnAt( Int32 i )
        {
            if this._cols != null && i >= 0 && i < this._cols.length
            {
                ret this._cols._getItem_( i )
            }
            ret null
        }

        public List<Float32> rowValues( Int32 r )
        {
            List<Float32> row = List<Float32>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> col = this._cols._getItem_( c )
                if r < col.length
                {
                    row.add( col._getItem_( r ) )
                }
                c = c + 1
            }
            ret row
        }

        # ── 切片：head / tail（R head/tail，默认 6）────────────
        public DataFrame head( Int32 n )
        {
            ret DataFrame._rowsByIndex( this, 0, n, 1 )
        }

        public DataFrame tail( Int32 n )
        {
            Int32 rc = this.rowCount()
            Int32 start = rc - n
            if start < 0
            {
                start = 0
            }
            ret DataFrame._rowsByIndex( this, start, rc, 1 )
        }

        # 按连续行区间取子表（start..end 半开；step 恒 1）
        static DataFrame _rowsByIndex( DataFrame df, Int32 start, Int32 end, Int32 step )
        {
            Int32 rc = df.rowCount()
            if start < 0 { start = 0 }
            if end > rc { end = rc }
            if end < start { end = start }
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = df.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> src = df._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = start
                while r < end
                {
                    col.add( src._getItem_( r ) )
                    r = r + step
                }
                cols.add( col )
                c = c + 1
            }
            DataFrame d = DataFrame()
            d._names = df._names
            d._cols = cols
            ret d
        }

        # ── 筛选 / 排序 ─────────────────────────────────────
        # 逻辑下标筛选（R df._getItem_( which, )）：which 与行数等长
        public DataFrame filter( List<bool> which )
        {
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> src = this._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < which.length
                {
                    if which._getItem_( r )
                    {
                        if r < src.length
                        {
                            col.add( src._getItem_( r ) )
                        }
                    }
                    r = r + 1
                }
                cols.add( col )
                c = c + 1
            }
            DataFrame d = DataFrame()
            d._names = this._names
            d._cols = cols
            ret d
        }

        # 按列排序（R df._getItem_( order(df$x), )）
        public DataFrame sortBy( string name, bool desc )
        {
            List<Float32> key = this.column( name )
            if key == null
            {
                ret this
            }
            List<Int32> order = Stats.order( key, desc )
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> src = this._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < order.length
                {
                    col.add( src._getItem_( order._getItem_( r ) ) )
                    r = r + 1
                }
                cols.add( col )
                c = c + 1
            }
            DataFrame d = DataFrame()
            d._names = this._names
            d._cols = cols
            ret d
        }

        # ── 描述统计（R summary；行序 min/q1/median/mean/q3/max）──
        public List<string> summaryLabels()
        {
            List<string> ls = List<string>()
            ls.add( "min" )
            ls.add( "q1" )
            ls.add( "median" )
            ls.add( "mean" )
            ls.add( "q3" )
            ls.add( "max" )
            ret ls
        }

        public DataFrame summary()
        {
            List<string> names = List<string>()
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> v = this._cols._getItem_( c )
                List<Float32> st = List<Float32>()
                st.add( Stats.minValue( v ) )
                st.add( Stats.quantile( v, 0.25f ) )
                st.add( Stats.median( v ) )
                st.add( Stats.mean( v ) )
                st.add( Stats.quantile( v, 0.75f ) )
                st.add( Stats.maxValue( v ) )
                cols.add( st )
                names.add( this._names._getItem_( c ) )
                c = c + 1
            }
            ret DataFrame.fromColumns( names, cols )
        }

        # ── 分组 / 频数 ─────────────────────────────────────
        # 按数值列分组（R split / aggregate；键按出现顺序）
        public StatsGroup groupBy( string name )
        {
            List<Float32> key = this.column( name )
            if key == null
            {
                ret null
            }
            ret StatsGroup._create( this, this.columnIndex( name ), key )
        }

        # 频数表（R table；直接调 Stats.table）
        public DataFrame tableOf( string name )
        {
            List<Float32> v = this.column( name )
            if v == null
            {
                ret null
            }
            ret Stats.table( v )
        }

        # ── pandas 性能优化扩展（runoob pandas/pandas-optimization）──
        # v0.2：网页方法族映射；SLang 无 lambda/委托，op 一律字符串分发
        #（沿用 summarise 的约定），见底部 _unaryOp/_binaryOp。

        # 向量化派生列（pandas df['C'] = df['A'] + df['B']，网页 §向量化操作
        # 优于逐行循环）：op ∈ add/sub/mul/div/pow/min/max（div 分母 0 得 0）。
        # 任一源列缺失返回原表；返回表经 copy，与原表不共享列引用
        public DataFrame mutate( string newName, string aName, string op, string bName )
        {
            List<Float32> a = this.column( aName )
            List<Float32> b = this.column( bName )
            if a == null || b == null
            {
                ret this
            }
            Int32 n = a.length
            if b.length < n
            {
                n = b.length
            }
            List<Float32> col = List<Float32>()
            Int32 i = 0
            while i < n
            {
                col.add( DataFrame._binaryOp( op, a._getItem_( i ), b._getItem_( i ) ) )
                i = i + 1
            }
            DataFrame d = this.copy()
            d._names.add( newName )
            d._cols.add( col )
            ret d
        }

        # 列级元素运算取值（pandas df['A'].apply(f) 的取值形态）：
        # 返回新算的列，不改表；源列缺失返回 null
        public List<Float32> applyColumnValues( string srcName, string op )
        {
            List<Float32> src = this.column( srcName )
            if src == null
            {
                ret null
            }
            List<Float32> vals = List<Float32>()
            Int32 i = 0
            while i < src.length
            {
                vals.add( DataFrame._unaryOp( op, src._getItem_( i ) ) )
                i = i + 1
            }
            ret vals
        }

        # 列级运算挂新列（pandas df['D'] = df['A'].apply(lambda x: x ** 2)，
        # 网页 §apply()）：返回表 = copy + 新列（op 见 _unaryOp）
        public DataFrame applyColumn( string newName, string srcName, string op )
        {
            List<Float32> vals = this.applyColumnValues( srcName, op )
            if vals == null
            {
                ret this
            }
            DataFrame d = this.copy()
            d._names.add( newName )
            d._cols.add( vals )
            ret d
        }

        # 全表元素级运算（pandas df.applymap(f)，网页 §applymap()）：
        # 每列逐元素 op（见 _unaryOp），返回新表
        public DataFrame applyMap( string op )
        {
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> src = this._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < src.length
                {
                    col.add( DataFrame._unaryOp( op, src._getItem_( r ) ) )
                    r = r + 1
                }
                cols.add( col )
                c = c + 1
            }
            DataFrame d = DataFrame()
            d._names = this._names
            d._cols = cols
            ret d
        }

        # 全表元素级与常量运算（pandas df.applymap(lambda x: x * 10)）：
        # op ∈ add/sub/mul/div/pow/min/max（k 为常量操作数）
        public DataFrame applyMapWith( string op, Float32 k )
        {
            List<List<Float32>> cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                List<Float32> src = this._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < src.length
                {
                    col.add( DataFrame._binaryOp( op, src._getItem_( r ), k ) )
                    r = r + 1
                }
                cols.add( col )
                c = c + 1
            }
            DataFrame d = DataFrame()
            d._names = this._names
            d._cols = cols
            ret d
        }

        # 键快查行号（pandas set_index('A') 后 df.loc[2] 的索引查找面，
        # 网页 §使用合适的索引：键查找走 loc 族，避免全表 filter 重建）：
        # 返回首个命中行号，未命中 -1
        public Int32 locIndex( string keyName, Float32 key )
        {
            List<Float32> v = this.column( keyName )
            if v == null
            {
                ret -1
            }
            Int32 i = 0
            while i < v.length
            {
                if v._getItem_( i ) == key
                {
                    ret i
                }
                i = i + 1
            }
            ret -1
        }

        # 键快查整行（pandas df.loc[2] → 行 Series；本实现为行值列表），
        # 未命中返回 null
        public List<Float32> locRow( string keyName, Float32 key )
        {
            Int32 r = this.locIndex( keyName, key )
            if r < 0
            {
                ret null
            }
            ret this.rowValues( r )
        }

        # 深拷贝（pandas df.copy()）：names 与每列全复制。head/tail/filter/
        # sortBy 等只读方法共享原列引用（零拷贝）；原地修改
        #（setValue/setWhere）前先 copy，避免旁改共享列
        public DataFrame copy()
        {
            DataFrame d = DataFrame()
            d._names = List<string>()
            d._cols = List<List<Float32>>()
            Int32 nc = this.colCount()
            Int32 c = 0
            while c < nc
            {
                d._names.add( this._names._getItem_( c ) )
                List<Float32> src = this._cols._getItem_( c )
                List<Float32> col = List<Float32>()
                Int32 r = 0
                while r < src.length
                {
                    col.add( src._getItem_( r ) )
                    r = r + 1
                }
                d._cols.add( col )
                c = c + 1
            }
            ret d
        }

        # 单元格原地赋值（pandas df.loc[r, 'A'] = v）
        public void setValue( Int32 row, string name, Float32 value )
        {
            Int32 ci = this.columnIndex( name )
            if ci < 0
            {
                ret
            }
            List<Float32> col = this._cols._getItem_( ci )
            if row >= 0 && row < col.length
            {
                col._setItem_( row, value )
            }
        }

        # 条件批量赋值（pandas df.loc[mask, 'A'] = 0 —— 网页 §避免链式赋值：
        # 链式写法 df['A'][mask] = 0 引发 SettingWithCopy 警告且可能丢改，
        # 正确面即本入口；which 与行数等长，超出列长自动截断）
        public void setWhere( string name, List<bool> which, Float32 value )
        {
            Int32 ci = this.columnIndex( name )
            if ci < 0
            {
                ret
            }
            List<Float32> col = this._cols._getItem_( ci )
            Int32 n = which.length
            if n > col.length
            {
                n = col.length
            }
            Int32 i = 0
            while i < n
            {
                if which._getItem_( i )
                {
                    col._setItem_( i, value )
                }
                i = i + 1
            }
        }

        # 键合并（pandas pd.merge(df1, df2, on='ID', how='inner')，网页 §合并
        # 操作优化）：how ∈ inner（键交集）/ left（本表全保留）/ right（other
        # 全保留）/ outer（全保留，缺失侧补 0）；键列输出仅一份居首；两表非键
        # 重名列加后缀 _x（本表）/_y（other），同 pandas 默认。other 同键多行
        # 时逐行配对展开。O(n*m) 朴素键查找——中小表够用
        public DataFrame merge( DataFrame other, string on, string how )
        {
            if other == null
            {
                ret null
            }
            Int32 ka = this.columnIndex( on )
            Int32 kb = other.columnIndex( on )
            if ka < 0 || kb < 0
            {
                ret null
            }
            bool wantLeft = ( how == "left" )
            bool wantRight = ( how == "right" )
            bool wantOuter = ( how == "outer" )
            # 输出列：on 键居首 + 本表其余列（重名加 _x）+ other 其余列（重名加 _y）
            List<string> names = List<string>()
            names.add( on )
            Int32 ncA = this.colCount()
            Int32 c = 0
            while c < ncA
            {
                if c != ka
                {
                    string nm = this._names._getItem_( c )
                    if nm != on && other.has( nm )
                    {
                        nm = nm + "_x"
                    }
                    names.add( nm )
                }
                c = c + 1
            }
            Int32 ncB = other.colCount()
            c = 0
            while c < ncB
            {
                if c != kb
                {
                    string nm = other._names._getItem_( c )
                    if nm != on && this.has( nm )
                    {
                        nm = nm + "_y"
                    }
                    names.add( nm )
                }
                c = c + 1
            }
            # 行配对：内层全配对展开 + 按需补未匹配行
            List<List<Float32>> rows = List<List<Float32>>()
            List<Float32> keysA = this._cols._getItem_( ka )
            List<Float32> keysB = other._cols._getItem_( kb )
            Int32 na = this.rowCount()
            Int32 nb = other.rowCount()
            Int32 ra = 0
            while ra < na
            {
                Float32 kv = keysA._getItem_( ra )
                bool matched = false
                Int32 rb = 0
                while rb < nb
                {
                    if keysB._getItem_( rb ) == kv
                    {
                        rows.add( DataFrame._mergeRow( this, other, ka, kb, ra, rb ) )
                        matched = true
                    }
                    rb = rb + 1
                }
                if !matched && ( wantLeft || wantOuter )
                {
                    rows.add( DataFrame._mergeRow( this, other, ka, kb, ra, -1 ) )
                }
                ra = ra + 1
            }
            if wantRight || wantOuter
            {
                Int32 rb2 = 0
                while rb2 < nb
                {
                    Float32 kv = keysB._getItem_( rb2 )
                    bool matched = false
                    Int32 ra2 = 0
                    while ra2 < na
                    {
                        if keysA._getItem_( ra2 ) == kv
                        {
                            matched = true
                            break
                        }
                        ra2 = ra2 + 1
                    }
                    if !matched
                    {
                        rows.add( DataFrame._mergeRow( this, other, ka, kb, -1, rb2 ) )
                    }
                    rb2 = rb2 + 1
                }
            }
            ret DataFrame.fromRows( names, rows )
        }

        # 类别编码（pandas astype('category') 的核心收益，网页 §category 类型：
        # 重复值以小整数码代替原值存储）：返回每行其值的类别码
        #（按首次出现顺序编号 0..k-1）；源列缺失返回空表
        public List<Float32> codesOf( string name )
        {
            List<Float32> v = this.column( name )
            List<Float32> codes = List<Float32>()
            if v == null
            {
                ret codes
            }
            List<Float32> levels = List<Float32>()
            Int32 i = 0
            while i < v.length
            {
                Float32 x = v._getItem_( i )
                Int32 li = -1
                Int32 j = 0
                while j < levels.length
                {
                    if levels._getItem_( j ) == x
                    {
                        li = j
                        break
                    }
                    j = j + 1
                }
                if li < 0
                {
                    levels.add( x )
                    li = levels.length - 1
                }
                codes.add( SystemConvertFloat32( li ) )
                i = i + 1
            }
            ret codes
        }

        # 类别去重值（pandas cat.categories；按首次出现顺序），
        # 与 codesOf 配对即 pandas factorize
        public List<Float32> levelsOf( string name )
        {
            List<Float32> v = this.column( name )
            List<Float32> levels = List<Float32>()
            if v == null
            {
                ret levels
            }
            Int32 i = 0
            while i < v.length
            {
                Float32 x = v._getItem_( i )
                bool found = false
                Int32 j = 0
                while j < levels.length
                {
                    if levels._getItem_( j ) == x
                    {
                        found = true
                        break
                    }
                    j = j + 1
                }
                if !found
                {
                    levels.add( x )
                }
                i = i + 1
            }
            ret levels
        }

        # CSV 文本（doc/27 P3）：表头行 + 数据行，数值经 DrawMath.format。
        # 为什么添加：CSV 文本是 Excel/RTable 联动的跨模块稳定边界（doc/27 D9），
        # DataFrame 此前只有入口（fromCsv）没有出口；这里补齐双向。
        public string toCsvText()
        {
            StringBuilder sb = StringBuilder()
            Int32 c = 0
            while c < this._names.length
            {
                if c > 0
                {
                    sb.write( "," )
                }
                sb.write( this._names._getItem_( c ) )
                c = c + 1
            }
            sb.write( "\n" )
            Int32 r = 0
            while r < this.rowCount()
            {
                Int32 q = 0
                while q < this._cols.length
                {
                    if q > 0
                    {
                        sb.write( "," )
                    }
                    sb.write( DrawMath.format( this._cols._getItem_( q )._getItem_( r ) ) )
                    q = q + 1
                }
                sb.write( "\n" )
                r = r + 1
            }
            ret sb.toString()
        }

        # ── 内部 ───────────────────────────────────────────
        # 一元元素运算（apply 族 op 集；网页 §apply()/applymap()——SLang 无
        # lambda/委托，沿用 summarise 的字符串分发约定；未知 op 原样透传）
        static Float32 _unaryOp( string op, Float32 x )
        {
            if op == "square"
            {
                ret x * x
            }
            if op == "sqrt"
            {
                ret Mathf.sqrt( x )
            }
            if op == "abs"
            {
                ret Mathf.abs( x )
            }
            if op == "neg"
            {
                ret 0.0f - x
            }
            if op == "log"
            {
                ret Mathf.log( x )
            }
            if op == "exp"
            {
                ret Mathf.exp( x )
            }
            if op == "floor"
            {
                ret Mathf.floor( x )
            }
            if op == "ceil"
            {
                ret Mathf.ceil( x )
            }
            if op == "round"
            {
                ret Mathf.round( x )
            }
            ret x
        }

        # 二元列/常量运算（mutate/applyMapWith op 集；div 分母 0 得 0，
        # 未知 op 透传左值）
        static Float32 _binaryOp( string op, Float32 a, Float32 b )
        {
            if op == "add"
            {
                ret a + b
            }
            if op == "sub"
            {
                ret a - b
            }
            if op == "mul"
            {
                ret a * b
            }
            if op == "div"
            {
                if b == 0.0f
                {
                    ret 0.0f
                }
                ret a / b
            }
            if op == "pow"
            {
                ret Mathf.pow( a, b )
            }
            if op == "min"
            {
                ret Mathf.min( a, b )
            }
            if op == "max"
            {
                ret Mathf.max( a, b )
            }
            ret a
        }

        # 分块行号区间判定（fromCsvRange 内部）：take < 0 表示取到末尾
        static bool _rowInRange( Int32 idx, Int32 skip, Int32 take )
        {
            if idx < skip
            {
                ret false
            }
            if take < 0
            {
                ret true
            }
            ret idx < skip + take
        }

        # 合并单行（merge 内部）：ra/rb 任一为 -1 时该侧数据列补 0，
        # 键取存在的一侧
        static List<Float32> _mergeRow( DataFrame a, DataFrame b, Int32 ka, Int32 kb, Int32 ra, Int32 rb )
        {
            List<Float32> row = List<Float32>()
            Float32 kv = 0.0f
            if ra >= 0
            {
                kv = a._cols._getItem_( ka )._getItem_( ra )
            }
            if rb >= 0
            {
                kv = b._cols._getItem_( kb )._getItem_( rb )
            }
            row.add( kv )
            Int32 ncA = a.colCount()
            Int32 c = 0
            while c < ncA
            {
                if c != ka
                {
                    if ra >= 0
                    {
                        row.add( a._cols._getItem_( c )._getItem_( ra ) )
                    }
                    else
                    {
                        row.add( 0.0f )
                    }
                }
                c = c + 1
            }
            Int32 ncB = b.colCount()
            c = 0
            while c < ncB
            {
                if c != kb
                {
                    if rb >= 0
                    {
                        row.add( b._cols._getItem_( c )._getItem_( rb ) )
                    }
                    else
                    {
                        row.add( 0.0f )
                    }
                }
                c = c + 1
            }
            ret row
        }

        _init_()
        {
            this._names = List<string>()
            this._cols = List<List<Float32>>()
        }
    }

    # =====================================================================
    # StatsGroup —— 分组聚合（R aggregate / dplyr group_by %>% summarise）
    # =====================================================================
    public class StatsGroup
    {
        DataFrame _df = null
        Int32 _keyCol = 0
        List<Float32> _keys = null
        List<List<Int32>> _members = null

        # 构造：按 key 列把行索引分组（键按出现顺序去重）
        static StatsGroup _create( DataFrame df, Int32 keyCol, List<Float32> key )
        {
            StatsGroup g = StatsGroup()
            g._df = df
            g._keyCol = keyCol
            g._keys = List<Float32>()
            g._members = List<List<Int32>>()
            Int32 n = key.length
            Int32 i = 0
            while i < n
            {
                Float32 kv = key._getItem_( i )
                Int32 gi = -1
                Int32 k = 0
                while k < g._keys.length
                {
                    if g._keys._getItem_( k ) == kv
                    {
                        gi = k
                    }
                    k = k + 1
                }
                if gi < 0
                {
                    g._keys.add( kv )
                    List<Int32> grp = List<Int32>()
                    grp.add( i )
                    g._members.add( grp )
                }
                else
                {
                    g._members._getItem_( gi ).add( i )
                }
                i = i + 1
            }
            ret g
        }

        public Int32 keyCount()
        {
            if this._keys == null
            {
                ret 0
            }
            ret this._keys.length
        }

        public Float32 keyAt( Int32 ki )
        {
            if ki >= 0 && ki < this._keys.length
            {
                ret this._keys._getItem_( ki )
            }
            ret 0.0f
        }

        public Int32 sizeOf( Int32 ki )
        {
            if ki >= 0 && ki < this._members.length
            {
                ret this._members._getItem_( ki ).length
            }
            ret 0
        }

        # ── 组内聚合原语（R aggregate FUN）──────────────────
        List<Float32> _valuesOf( Int32 ki, string colName )
        {
            List<Float32> vals = List<Float32>()
            Int32 ci = this._df.columnIndex( colName )
            if ci < 0
            {
                ret vals
            }
            List<Float32> src = this._df._cols._getItem_( ci )
            Int32 m = this._members._getItem_( ki ).length
            Int32 j = 0
            while j < m
            {
                Int32 row = this._members._getItem_( ki )._getItem_( j )
                if row < src.length
                {
                    vals.add( src._getItem_( row ) )
                }
                j = j + 1
            }
            ret vals
        }

        public Float32 sum( Int32 ki, string colName )
        {
            ret Stats.sum( this._valuesOf( ki, colName ) )
        }

        public Float32 mean( Int32 ki, string colName )
        {
            ret Stats.mean( this._valuesOf( ki, colName ) )
        }

        public Float32 minValue( Int32 ki, string colName )
        {
            ret Stats.minValue( this._valuesOf( ki, colName ) )
        }

        public Float32 maxValue( Int32 ki, string colName )
        {
            ret Stats.maxValue( this._valuesOf( ki, colName ) )
        }

        public Float32 median( Int32 ki, string colName )
        {
            ret Stats.median( this._valuesOf( ki, colName ) )
        }

        public Float32 sd( Int32 ki, string colName )
        {
            ret Stats.sd( this._valuesOf( ki, colName ) )
        }

        public Int32 countOf( Int32 ki )
        {
            ret this.sizeOf( ki )
        }

        # ── 一键聚合（R aggregate；func ∈ count/sum/mean/min/max/median/sd）
        # 返回 DataFrame：列 "group"（键值）+ "<func>"（结果）
        public DataFrame summarise( string valueCol, string func )
        {
            List<string> names = List<string>()
            names.add( "group" )
            names.add( func )
            List<Float32> ks = List<Float32>()
            List<Float32> rs = List<Float32>()
            Int32 kc = this.keyCount()
            Int32 ki = 0
            while ki < kc
            {
                ks.add( this.keyAt( ki ) )
                Float32 r = 0.0f
                if func == "count"
                {
                    r = SystemConvertFloat32( this.countOf( ki ) )
                }
                if func == "sum"
                {
                    r = this.sum( ki, valueCol )
                }
                if func == "mean"
                {
                    r = this.mean( ki, valueCol )
                }
                if func == "min"
                {
                    r = this.minValue( ki, valueCol )
                }
                if func == "max"
                {
                    r = this.maxValue( ki, valueCol )
                }
                if func == "median"
                {
                    r = this.median( ki, valueCol )
                }
                if func == "sd"
                {
                    r = this.sd( ki, valueCol )
                }
                rs.add( r )
                ki = ki + 1
            }
            List<List<Float32>> cols = List<List<Float32>>()
            cols.add( ks )
            cols.add( rs )
            ret DataFrame.fromColumns( names, cols )
        }
    }
}