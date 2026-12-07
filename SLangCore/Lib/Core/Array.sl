
public class Array<T> interface IIterable<T>, IIterator<T>
{
    int _length = 0
    Type _type = null;
    int _index = 0;
    T _current = null
       
    public static Array<T> create( int length )
    {
        var arr = Array<T>(length)
        ret arr
    }

    _init_( int __len )
    {         
        this._length = __len
    }
    get int length(){ ret this._length }

    public void fill(T value, int startIndex = 0, int count = -1 )
    {
        if startIndex < 0 || startIndex >= this._length
        {
            ret
        }
        #count==0：默认从 startIndex 填到 _length 末尾；
        #count>0：精确填 count 个（超过 capacity 剩余槽位则截断），
        #此前 elif 把 count 覆盖成 capacity-startIndex，导致 fill(33,2,3) 填到 capacity 末尾。
        if( count == 0 )
        {
            count = this._length - startIndex
        }
        elif count > 0
        {
            if count > this._length - startIndex
            {
                count = this._length - startIndex
            }
        }
        else
        {
            SystemPrint("Array.fill: index out of range")
            ret
        }
        SystemArrayFillValue(this, startIndex, count, value )        
    }
    #切片：把 [start, start+length) 物化到 VM 独立位置的新数组（快照，与源内存完全独立）。
    #取的时候有缓存：源数组记忆最近一次切片（键 start/length/变更序号），未变更期间
    #重复请求同一切片直接复用缓存数组（镜像 Range.toArray 的 _toArrayCache 语义）；
    #任何元素写入都会使缓存失效并重新物化。变量赋值过程使用该独立位置。
    #语义与 List.getRange 一致：start 非法或 length<=0 返回 null；越界截断到末尾。
    public Array<T> getSlice( int start, int length )
    {
        ret SystemArrayGetSlice(this, start, length)
    }
    #接口层
    override void reset()
    {
        this._index = -1;
        this._current = null
    }
    override bool moveNext()
    {
        #foreach 热路径：游标推进/取值/_current 回填全部在 VM 层完成
        ret SystemArrayMoveNext( this )
    }
    override get T current()
    {
        ret this._current;
    }
    override set void current( T val )
    {
        SystemArraySetValueThis(this, this._index, val)
        this._current = val
    }
    override get IIterator<T> iterator()
    {
        ret this
    }
    get int index()
    {
        ret this._index;
    }
    set void index( int ind )
    {
        if( ind < 0 )
        {
            #throw error("");
            ret
        }
        if( ind >= this._length )
        {
            #throw error("超出了范围")
            ret 
        }
        this._index = ind;
        this._current = SystemArrayGetValueThis(this, ind) as T
    }
    override void _setItem_( int __index, T val )
    {
        SystemArraySetValueThis(this, __index, val)
    }
    override T _getItem_( int __index )
    {
        ret SystemArrayGetValueThis(this, __index) as T
    }
    public void forEach( Function callback )
    {
        #遍历分发下沉 VM 层：C 层逐元素回调闭包（ctx_arr 作为隐藏 Argument 0）
        SystemArrayForEach( this, callback )
    }
    override string toString()
    {
        #VM 层一次成型拼接 "[a,b,c]"，消除 SL 层循环内逐次相加的 O(n^2) 分配
        ret SystemArrayToString( this )
    }
}

#!
var iter = a1.iterator()  使用a1.type 变成T
bool f = false
v = null
label start
if f = iter.moveNext()
{
    v = iter.current()
    then_statement
    goto start
}
v = null
!#        