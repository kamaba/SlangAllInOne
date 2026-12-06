# =========================================================================
# Std/RData/RFactor.sl —— R factor（分类变量：levels + 整数编码）
#
# 用于把 CSV 里的分类列映射成可统计、可画柱状图的离散数据结构。
# 纯 SL，零原生依赖。
# =========================================================================

public class RData.RFactor
{
    List<Int32> _codes = null
    List<string> _levels = null

    public static RFactor fromStrings( List<string> labels )
    {
        RFactor f = new()
        f._codes = List<Int32>()
        f._levels = List<string>()
        Int32 i = 0
        while i < labels.length
        {
            string lab = labels._getItem_( i )
            Int32 code = RFactor.indexOf( f._levels, lab )
            if code < 0
            {
                f._levels.add( lab )
                code = f._levels.length - 1
            }
            f._codes.add( code )
            i = i + 1
        }
        ret f
    }

    public static RFactor fromCodes( List<Int32> codes, List<string> levels )
    {
        RFactor f = new()
        f._codes = codes
        f._levels = levels
        ret f
    }

    static Int32 indexOf( List<string> list, string text )
    {
        Int32 i = 0
        while i < list.length
        {
            if list._getItem_( i ) == text { ret i }
            i = i + 1
        }
        ret -1
    }

    public Int32 length()
    {
        if this._codes == null { ret 0 }
        ret this._codes.length
    }

    public Int32 levelCount()
    {
        if this._levels == null { ret 0 }
        ret this._levels.length
    }

    public Int32 codeAt( Int32 index )
    {
        if this._codes == null { ret -1 }
        if index < 0 || index >= this._codes.length { ret -1 }
        ret this._codes._getItem_( index )
    }

    public string levelAt( Int32 index )
    {
        if this._levels == null { ret "" }
        if index < 0 || index >= this._levels.length { ret "" }
        ret this._levels._getItem_( index )
    }

    public string labelAt( Int32 index )
    {
        ret this.levelAt( this.codeAt( index ) )
    }

    public Int32 countOf( Int32 level )
    {
        Int32 n = 0
        Int32 i = 0
        while i < this.length()
        {
            if this.codeAt( i ) == level { n = n + 1 }
            i = i + 1
        }
        ret n
    }

    public List<Int32> counts()
    {
        List<Int32> res = List<Int32>()
        Int32 i = 0
        while i < this.levelCount()
        {
            res.add( this.countOf( i ) )
            i = i + 1
        }
        ret res
    }

    public List<string> levels()
    {
        List<string> res = List<string>()
        Int32 i = 0
        while i < this.levelCount()
        {
            res.add( this.levelAt( i ) )
            i = i + 1
        }
        ret res
    }

    # ---- r5 新增：CSV 联动与频数表出口（doc/27 §4.2）----
    #R 的 factor(c("a","b")) 文本通道：CSV 全部单元格按序展平为标签序列
    #为什么添加：补齐 RVector.ofCsv 对应的因子侧入口，labels 不再只能来自 List<string>
    public static RFactor ofCsv( string text )
    {
        List<string> labels = List<string>()
        if text != null && text.length > 0
        {
            BaseCsv csv = BaseCsv.parseNoHeader( text )
            Int32 r = 0
            while r < csv.rowCount
            {
                Int32 c = 0
                while c < csv.columnCount
                {
                    labels.add( csv.table.getStr( r, c, "" ) )
                    c = c + 1
                }
                r = r + 1
            }
        }
        ret RFactor.fromStrings( labels )
    }

    #编码序列还原为标签序列（R 的 as.character(factor) 语义）
    public List<string> asStrings()
    {
        List<string> res = List<string>()
        Int32 i = 0
        while i < this.length()
        {
            res.add( this.labelAt( i ) )
            i = i + 1
        }
        ret res
    }

    #R 的 table() 频数表：level/count 两列 RTable（Q8 定案；引擎 plotDf / QTable 灌数可直接消费）
    #为什么添加：旧版只有 counts() 的裸 Int32 列表，缺结构化频数表出口
    public RTable table()
    {
        RTable t = RTable.frame()
        t.addFactorColumn( "level", this.levels() )
        List<Float32> countVals = List<Float32>()
        Int32 i = 0
        while i < this.levelCount()
        {
            countVals.add( SystemConvertFloat32( this.countOf( i ) ) )
            i = i + 1
        }
        t.addNumericColumn( "count", countVals )
        ret t
    }

    #频数表 CSV 导出（复用 RTable.toCsvText 的 VM 转义，标签含逗号也安全）
    public string toCsvText()
    {
        ret this.table().toCsvText()
    }
}
