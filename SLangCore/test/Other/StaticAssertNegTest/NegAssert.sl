import Std;

# 负例 A：static_assert 条件求值为 false → LID 23036
class StaticAssertNegA
{
    static const Int32 LIMIT = 4

    static_assert(LIMIT > 10, "边界必须大于 10")
}

# 负例 B：条件无法折叠为 Bool 常量（函数调用）→ LID 23037
class StaticAssertNegB
{
    static Int32 runtimeValue()
    {
        ret 42
    }

    static_assert(runtimeValue() > 0)
}
