import Std;
import Core;

ListTest
{
    # 测试基本 add + length
    static testBasicAdd()
    {
        Console.println("===== testBasicAdd =====")
        Core.List<int> list = new()
        list.add(10)
        list.add(20)
        list.add(30)
        Console.println("length = " + list.length)
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list._getItem_(i))
        }
    }
    static testBasicInitializer()
    { 
         Console.println("===== testBasicInitializer =====")        
        list = List<int>(4){123,456,789}
         for i = 0, i < list.length, i++
         {
            Console.println("list[" + i + "] = " + list._getItem_(i))
         }     
    }

    # 测试带初始容量的构造
    static testCapacityConstructor()
    {
        Console.println("===== testCapacityConstructor =====")
        Core.List<int> list = Core.List<int>(8)
        Console.println("capacity = " + list.capacity)
        list.add(1)
        list.add(2)
        Console.println("length = " + list.length)
        Console.println("capacity = " + list.capacity)
    }

    # 测试扩容 (0->4->8->16)
    static testGrow()
    {
        Console.println("===== testGrow =====")
        Core.List<int> list = new()
        Console.println("init capacity = " + list.capacity)
        for i = 0, i < 10, i++
        {
            list.add(i * 5)
        }
        Console.println("after 10 adds, length = " + list.length)
        Console.println("after 10 adds, capacity = " + list.capacity)
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list._getItem_(i))
        }
    }

    # 测试 insert
    static testInsert()
    {
        Console.println("===== testInsert =====")
        List<int> list = new()
        list.add(1)
        list.add(3)
        list.add(4)
        list.insert(1, 2)
        Console.println("after insert at 1, length = " + list.length)
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list[i].toString() )
        }
    }

    # 测试 removeAt
    static testRemoveAt()
    {
        Console.println("===== testRemoveAt =====")
        Core.List<int> list = new(6)
        list.add(10)
        list.add(20)
        list.add(30)
        list.add(40)
        list.removeAt(1)
        list.remove(40 );
        Console.println("after removeAt(1), length = " + list.length)
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list._getItem_(i))
        }
    }

    # 测试 clear
    static testClear()
    {
        Console.println("===== testClear =====")
        List<int> list = Core.List<int>()
        list.add(1)
        list.add(2)
        list.add(3)
        Console.println("before clear, length = " + list.length + "capacity = " + list.capacity )
        list.clear()
        Console.println("after clear, length = " + list.length + "capacity = " + list.capacity)
    }

    # 测试 fill
    static testFill()
    {
        Console.println("===== testFill =====")
        List<int> list = Core.List<int>(5)
        Console.println("===== testFill capacity=====" + list.capacity )
        list.add(0)
        list.add(0)
        list.add(0)
        
        list.fill(99)
        for i = 0, i < list.length, i++
        {
            Console.println("list1[" + i + "] = " + list._getItem_(i) )
        }


        list.fill(66,1)
        for i = 0, i < list.length, i++
        {
            Console.println("list2[" + i + "] = " + list._getItem_(i) )
        }
        


        list.fill(33,2,3)
        for i = 0, i < list.length, i++
        {
            Console.println("list3[" + i + "] = " + list._getItem_(i) )
        }
    }

    # 测试 ensureCapacity
    static testEnsureCapacity()
    {
        Console.println("===== testEnsureCapacity =====")
        Core.List<int> list = new()
        Console.println("init capacity = " + list.capacity)
        list.ensureCapacity(20)
        Console.println("after ensureCapacity(20), capacity = " + list.capacity)
    }

    # 测试 setValue + getValue
    static testSetGetValue()
    {
        Console.println("===== testSetGetValue =====")
        List<int> list = Core.List<int>(10)
        list.add(100)
        list.add(200)
        list._setItem_(0, 999)
        list[4] = 888
        list.$3 = 777
        Console.println("list.getValue(0) = " + list._getItem_(0)?.toString() )
        Console.println("list.getValue(1) = " + list._getItem_(1)?.toString() )
        Console.println("list.getValue(2) = " + list._getItem_(2)?.toString() )
        Console.println("list.getValue(3) = " + list[3].toString() )
        Console.println("list.getValue(4) = " + list.$4.toString() )
    }

    # 测试迭代器 (IIterable/IIterator)
    static testIterator()
    {
        Console.println("===== testIterator =====")
        Core.List<int> list = new()
        list.add(1)
        list.add(2)
        list.add(3)
        list.add(4)
        list.add(5)
        list.reset()
        while list.moveNext()
        {
            Console.println("iter: " + list.current)
        }
    }

    # 测试 toString
    static testToString()
    {
        Console.println("===== testToString =====")
        Core.List<int> list = new()
        list.add(1)
        list.add(2)
        list.add(3)
        Console.println("toString: " + list.toString())
    }

    # 测试 string 类型 List
    static testStringList()
    {
        Console.println("===== testStringList =====")
        Core.List<string> list = new()
        list.add("hello")
        list.add("world")
        list.add("!")
        Console.println("length = " + list.length)
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list._getItem_(i))
        }
    }

    # 测试 toArray
    static testToArray()
    {
        Console.println("===== testToArray =====")
        Core.List<int> list = new()
        list.add(10)
        list.add(20)
        list.add(30)
        Array<int> arr = list.toArray()
        Console.println("arr.length = " + arr.length)
        for i = 0, i < arr.length, i++
        {
            Console.println("arr[" + i + "] = " + arr[i] )
        }
    }
    # 测试 object
    static testForObject()
    {
        Console.println("===== testToArray =====")
        Core.List<object> list = new()
        list.add(10)
        list.add("aaa")
        list.add([1,2,3])
       
        for i = 0, i < list.length, i++
        {
            Console.println("list[" + i + "] = " + list[i].toString() )
        }
    }

    # 测试 isEmpty / isNotEmpty
    static testIsEmpty()
    {
        Console.println("===== testIsEmpty =====")
        Core.List<int> list = new()
        Console.println("empty: isEmpty = " + list.isEmpty + ", isNotEmpty = " + list.isNotEmpty)
        list.add(1)
        Console.println("after add: isEmpty = " + list.isEmpty + ", isNotEmpty = " + list.isNotEmpty)
        list.clear()
        Console.println("after clear: isEmpty = " + list.isEmpty + ", isNotEmpty = " + list.isNotEmpty)
    }

    # 测试 first / last
    static testFirstLast()
    {
        Console.println("===== testFirstLast =====")
        Core.List<int> list = new()
        Console.println("empty: first = " + list.first + ", last = " + list.last)
        list.add(10)
        list.add(20)
        list.add(30)
        Console.println("first = " + list.first)
        Console.println("last = " + list.last)
        list.removeAt(list.length - 1)
        Console.println("after remove last: first = " + list.first + ", last = " + list.last)
    }

    # 测试 indexOf / lastIndexOf / contains
    static testIndexOfContains()
    {
        Console.println("===== testIndexOfContains =====")
        Core.List<int> list = new()
        list.add(10)
        list.add(20)
        list.add(30)
        list.add(20)
        Console.println("indexOf(20) = " + list.indexOf(20))
        Console.println("lastIndexOf(20) = " + list.lastIndexOf(20))
        Console.println("indexOf(99) = " + list.indexOf(99))
        Console.println("contains(30) = " + list.contains(30))
        Console.println("contains(99) = " + list.contains(99))

        Core.List<string> slist = new()
        slist.add("aa")
        slist.add("bb")
        Console.println("slist.indexOf(\"bb\") = " + slist.indexOf("bb"))
        Console.println("slist.contains(\"cc\") = " + slist.contains("cc"))
    }

    # 测试 addRange
    static testAddRange()
    {
        Console.println("===== testAddRange =====")
        Core.List<int> list = new()
        list.add(1)
        list.add(2)
        Core.List<int> other = new()
        other.add(3)
        other.add(4)
        other.add(5)
        list.addRange(other)
        Console.println("after addRange, length = " + list.length)
        Console.println("list = " + list.toString())
        Core.List<int> nullList = null
        list.addRange(nullList)
        Console.println("after addRange(null), length = " + list.length)
    }

    # 测试 insertRange
    static testInsertRange()
    {
        Console.println("===== testInsertRange =====")
        Core.List<int> list = new()
        list.add(1)
        list.add(5)
        Core.List<int> other = new()
        other.add(2)
        other.add(3)
        other.add(4)
        list.insertRange(1, other)
        Console.println("after insertRange(1), length = " + list.length)
        Console.println("list = " + list.toString())
        list.insertRange(-1, other)
        Console.println("after insertRange(-1), length = " + list.length)
    }

    # 测试 removeRange
    static testRemoveRange()
    {
        Console.println("===== testRemoveRange =====")
        Core.List<int> list = new()
        for i = 0, i < 6, i++
        {
            list.add(i)
        }
        Console.println("before removeRange: " + list.toString())
        list.removeRange(2, 2)
        Console.println("after removeRange(2,2): " + list.toString() + ", length = " + list.length)
        list.removeRange(1, 100)
        Console.println("after removeRange(1,100) clamp: " + list.toString() + ", length = " + list.length)
        list.removeRange(0, 0)
        Console.println("after removeRange(0,0) noop: " + list.toString() + ", length = " + list.length)
    }

    # 测试 reverse
    static testReverse()
    {
        Console.println("===== testReverse =====")
        Core.List<int> list = new()
        for i = 0, i < 5, i++
        {
            list.add(i)
        }
        Console.println("before reverse: " + list.toString())
        list.reverse()
        Console.println("after reverse: " + list.toString())
        Core.List<int> empty = new()
        empty.reverse()
        Console.println("empty reverse ok, length = " + empty.length)
    }

    # 测试 getRange
    static testGetRange()
    {
        Console.println("===== testGetRange =====")
        Core.List<int> list = new()
        for i = 0, i < 6, i++
        {
            list.add(i * 10)
        }
        Core.List<int> sub = list.getRange(2, 2)
        Console.println("getRange(2,2) = " + sub.toString())
        Core.List<int> clamped = list.getRange(4, 100)
        Console.println("getRange(4,100) clamp = " + clamped.toString())
        Core.List<int> bad = list.getRange(99, 2)
        if bad == null
        {
            Console.println("getRange(99,2) = null")
        }
        else
        {
            Console.println("getRange(99,2) = " + bad.toString())
        }
    }

    # 测试三个新构造函数：从数组 / 从数组区间 / 从 Range
    static testConstructors()
    {
        Console.println("===== testConstructors =====")
        # 1. 从数组构造
        Array<int> arr = Array<int>(3)
        arr._setItem_(0, 1)
        arr._setItem_(1, 2)
        arr._setItem_(2, 3)
        Core.List<int> fromArray = Core.List<int>(arr)
        Console.println("fromArray: " + fromArray.toString() + ", length = " + fromArray.length)
        # 源数组后续修改不影响已拷贝的 list
        arr._setItem_(0, 99)
        Console.println("after src change: " + fromArray.toString())
        # 2. 从数组区间构造
        Core.List<int> slice = Core.List<int>(arr, 1, 1)
        Console.println("slice(1,1): " + slice.toString() + ", length = " + slice.length)
        Core.List<int> sliceClamp = Core.List<int>(arr, 2, 100)
        Console.println("slice(2,100) clamp: " + sliceClamp.toString() + ", length = " + sliceClamp.length)
        Core.List<int> sliceEmpty = Core.List<int>(arr, 5, 2)
        Console.println("slice(5,2) empty: length = " + sliceEmpty.length)
        # 3. 从 Range 构造
        Core.List<int> fromRange = Core.List<int>(Range<int>(0, 5))
        Console.println("fromRange(0,5): " + fromRange.toString() + ", length = " + fromRange.length)
        Core.List<int> fromRangeStep = Core.List<int>(Range<int>(10, 0, -2))
        Console.println("fromRange(10,0,-2): " + fromRangeStep.toString() + ", length = " + fromRangeStep.length)
        # 构造后可继续 add（验证容量状态正确）
        fromArray.add(4)
        Console.println("after add: " + fromArray.toString() + ", capacity = " + fromArray.capacity)
    }
    public void testInitListByOtherClass()
    {
        Console.println("===== testInitListByOtherClass =====")
    }

    # 测试 getSlice：切片物化到 VM 独立位置 + 缓存复用 + 变更失效
    static checkSlice( string title, bool ok )
    {
        if ok
        {
            Console.println( "[PASS] " + title )
        }
        else
        {
            Console.println( "[FAIL] " + title )
        }
    }
    static testGetSlice()
    {
        Console.println("===== testGetSlice =====")
        Core.List<int> list = new()
        for i = 0, i < 6, i++
        {
            list.add(i * 10)
        }
        # 1. 基本切片：[20,30,40]
        Array<int> s1 = list.getSlice(2, 3)
        bool basicOk = s1 != null
        if basicOk
        {
            basicOk = s1.length == 3
        }
        if basicOk
        {
            basicOk = s1._getItem_(0) == 20
        }
        if basicOk
        {
            basicOk = s1._getItem_(1) == 30
        }
        if basicOk
        {
            basicOk = s1._getItem_(2) == 40
        }
        checkSlice("基本切片 getSlice(2,3)=[20,30,40]", basicOk)

        # 2. 缓存复用：同参数（源未变更）再次切片返回同一独立位置的缓存数组
        Array<int> s2 = list.getSlice(2, 3)
        s2._setItem_(0, 999)
        Array<int> s3 = list.getSlice(2, 3)
        checkSlice("缓存复用：重复切片复用同一独立位置（s3[0]==999）", s3._getItem_(0) == 999)

        # 3. 切片独立：改切片不影响源
        checkSlice("改切片不影响源 list[2]==20", list._getItem_(2) == 20)

        # 4. 改源后缓存失效：重新切片反映源的新值（不含切片自身的改动）
        list._setItem_(2, 55)
        Array<int> s4 = list.getSlice(2, 3)
        bool freshOk = s4 != null
        if freshOk
        {
            freshOk = s4._getItem_(0) == 55
        }
        if freshOk
        {
            freshOk = s4._getItem_(1) == 30
        }
        if freshOk
        {
            freshOk = s4._getItem_(2) == 40
        }
        checkSlice("改源后缓存失效重物化 [55,30,40]", freshOk)

        # 5. 已取出的切片仍是旧快照（源变更不影响已物化切片）
        checkSlice("已物化切片保持旧快照 s3[0]==999", s3._getItem_(0) == 999)

        # 6. 越界截断：getSlice(4, 100) -> [40,50]
        Array<int> tail = list.getSlice(4, 100)
        bool clampOk = tail != null
        if clampOk
        {
            clampOk = tail.length == 2
        }
        if clampOk
        {
            clampOk = tail._getItem_(0) == 40
        }
        if clampOk
        {
            clampOk = tail._getItem_(1) == 50
        }
        checkSlice("越界截断 getSlice(4,100)=[40,50]", clampOk)

        # 7. 非法区间返回 null
        checkSlice("start 越界返回 null", list.getSlice(99, 2) == null)
        checkSlice("负 start 返回 null", list.getSlice(-1, 2) == null)
        checkSlice("length<=0 返回 null", list.getSlice(0, 0) == null)

        # 8. 引用元素列表（字符串）：切片元素逐个相等
        Core.List<string> strs = new()
        strs.add("aa")
        strs.add("bb")
        strs.add("cc")
        strs.add("dd")
        Array<string> ss = strs.getSlice(1, 2)
        bool refOk = ss != null
        if refOk
        {
            refOk = ss._getItem_(0) == "bb"
        }
        if refOk
        {
            refOk = ss._getItem_(1) == "cc"
        }
        checkSlice("字符串元素切片 [bb,cc]", refOk)

        # 9. 扩容换内部数组后切片仍正确
        Core.List<int> grown = new()
        for i = 0, i < 10, i++
        {
            grown.add(i)
        }
        Array<int> gs = grown.getSlice(3, 4)
        bool growOk = gs != null
        if growOk
        {
            growOk = gs._getItem_(0) == 3
        }
        if growOk
        {
            growOk = gs._getItem_(3) == 6
        }
        grown.add(100)
        grown.add(200)
        Array<int> gs2 = grown.getSlice(3, 4)
        if growOk
        {
            growOk = gs2._getItem_(0) == 3
        }
        if growOk
        {
            growOk = gs2._getItem_(3) == 6
        }
        checkSlice("扩容后切片正确 [3..6]", growOk)
    }

    static fun()
    {
        testBasicAdd()
        testBasicInitializer();
        testCapacityConstructor()
        testGrow()
        testInsert()
        testRemoveAt()
        testClear()
        testFill()
        testEnsureCapacity()
        testSetGetValue()
        testIterator()
        testToString()
        testStringList()
        testToArray()
        testForObject();
        testIsEmpty()
        testFirstLast()
        testIndexOfContains()
        testAddRange()
        testInsertRange()
        testRemoveRange()
        testReverse()
        testGetRange()
        testGetSlice()
        testConstructors()
    }
}
