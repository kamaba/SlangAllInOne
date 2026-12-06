# ============================================================
# FullAotProbe - 全局 AOT 模式（jsonc 顶层 "AOT": true）覆盖清单
#
# 目的：把「已实现（可发射 native）」与「无法实现（导出期 failed
#       回退 CVM 解释执行）」的 AOT 特性全部集中在一个工程里，
#       代码内逐方法标注，运行输出 + module.json manifest 的
#       aot.methods status 分布实证标注正确性。
#
# 标注约定（方法头注释）：
#   [AOT-OK]   = 已实现：manifest status=ok，运行期 native 分派
#   [AOT-FAIL] = 无法实现：manifest status=failed，运行期查表
#                miss 自动回退 CVM 解释器（行为与解释器一致）
#
# 每个方法自带 while 循环阻断 AutoInline（保持独立发射体，
# manifest 可见全部方法）。
# ============================================================

import Std;

# ────────────────────────────────────────────────────────────
# 共用类型
# ────────────────────────────────────────────────────────────

# try 体结果经静态字段中转（SL 约束：try 体内不允许赋值语句头）
public class FBox extends Object
{
    public static Int32 g = 0
}

# throw 只能抛 enum extends Error
public enum FErr extends Error
{
    Boom = { code = 1 }
}

# 全标量 data（Struct 槽 fastPath 布局）
data FVec2
{
    x = 0.0
    y = 0.0
}

# 带 String 引用成员的 data（成员槽 kind=2：引用成员访问
# 无桥 → 含此类访问的方法 failed 回退）
data FTagged
{
    tag = ""
    v = 0.0
}

public class FNum extends Object
{
    public Int32 m_val = 0

    public _init_( Int32 v )
    {
        this.m_val = v
    }

    public Int32 bump()
    {
        this.m_val = this.m_val + 1
        ret this.m_val
    }
}

# ────────────────────────────────────────────────────────────
# [AOT-OK] 已实现特性组（§3.1/§7.x 真实翻译）
# ────────────────────────────────────────────────────────────

public class OkMath extends Object
{
    # [AOT-OK] §3.1 整数算术 + 位运算真实翻译（含符号处理）
    public static Int32 Arith( Int32 a, Int32 b )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            r = ( a + b ) * 2 - 3
            r = r / 2 + ( a & b ) | ( a ^ b )
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.8 checked 溢出检测（obj 桥 svc 7 → 调用方 catch）
    public static Int32 CheckedAdd( Int32 a, Int32 b )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            checked
            {
                r = a + b
            }
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.7 本地 try/catch（native 帧内词法区域真翻译）
    public static Int32 LocalCatch( Int32 a ) throws
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            label guard
            {
                try
                {
                    FBox.g = Throwing.BoomAt( a )
                }
                catch
                {
                    FBox.g = 100
                }
            }
            r = FBox.g
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.3 字符串桥（LoadConstString intern + String+String
    # 走 value 桥 op 8 引用二元运算）
    public static String StrCat( Int32 n )
    {
        String s = ""
        Int32 i = 0
        while i < 1
        {
            s = "count=" + n.toString() + "!"
            i = i + 1
        }
        ret s
    }

    # [AOT-OK] §7.4 静态字段读写（value 桥 op 0/1）
    public static Int32 StaticField( Int32 v )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            FBox.g = v + 5
            r = FBox.g
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.5/§7.5a NewObject（obj 桥 svc 1）+ 成员视图桥
    # （value 桥 op 5/6 读写 class 实例成员）
    public static Int32 ObjectBump( Int32 v )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            FNum n = FNum( v )
            n.bump()
            r = n.m_val
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.5 原生数组读写（数组参数槽——参数槽类型经
    # TryResolveArrayType 解析为 ArrayI32；new 数组由解释侧调用方
    # 传入，native 体内按元素宽度直访）
    public static Int32 ArraySum( Int32[] a, Int32 n )
    {
        Int32 s = 0
        Int32 i = 0
        while i < n
        {
            a[i] = i * 2
            s = s + a[i]
            i = i + 1
        }
        ret s
    }

    # [AOT-OK] §7.5e/§7.5f struct 形参成员读写 + 调用后写回源对象
    #（native 缓冲 view + kind=2 编组回写通道）
    public static double StructScale( FVec2 v, double k )
    {
        double r = 0.0
        Int32 i = 0
        while i < 1
        {
            v.x = v.x * k
            v.y = v.y * k
            r = v.x + v.y
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.5b struct 返回（value 桥 op 7 marshal + identity）
    public static FVec2 StructMake( double x, double y )
    {
        FVec2 p = new()
        Int32 i = 0
        while i < 1
        {
            p.x = x
            p.y = y
            i = i + 1
        }
        ret p
    }

    # [AOT-OK] §7.1 模板方法单实例绑定（Pick<int> 恰一实例化）
    public static Int32 TemplatePick( Int32 v )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            r = TplOne.Pick<int>( v )
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.6a 闭包（字面量 NewClosure + 共享捕获 ctx 槽桥）
    public static String ClosureShare( Int32 v )
    {
        Int32 captured = v
        var f = function( Int32 a )
        {
            captured = captured + a
            ret captured
        }
        f( 10 )
        f( 20 )
        ret "shared=" + captured.toString()
    }

    # [AOT-OK] §7.6a 间接调用数据流解析（var f = obj.m; f(...) →
    # closure 桥 op 2 b=0 + 宿主虚重分派）。§7.6a 边界①：方法
    # 引用声明与调用必须同块（while/label 块边界断流）——声明
    # 挪进 while 体内即 ok（跨块形态见 FailMath.FuncSameBlock 反例）
    public static String IndirectRef( Int32 v )
    {
        var r = 0
        Int32 i = 0
        while i < 1
        {
            var d = FNum( v )
            var b = d.bump
            FBox.g = b( 5 )
            FBox.g = b( 7 )
            r = d.m_val
            i = i + 1
        }
        ret "state=" + r.toString() + ",last=" + FBox.g.toString()
    }

    # [AOT-OK] §7.6a op 1 NewMethodRef（桥产方法引用闭包——供
    # FAIL 组 FuncParam 作 Function 实参跨模消费）
    public static Int32 StaticAdd( Int32 a, Int32 b )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            r = a + b
            i = i + 1
        }
        ret r
    }

    # [AOT-OK] §7.5d 引用二元运算（String+String 经解释器
    # vm_exec_binary_op_sign 魔法方法管线）
    public static String RefBinary( Int32 n )
    {
        String s = "a"
        Int32 i = 0
        while i < n
        {
            s = s + "b"
            i = i + 1
        }
        ret s
    }

    # [AOT-OK] 反向桥：native 调含 String 的 failed 方法（解释 callee）
    public static String ReverseBridge( Int32 n )
    {
        String s = ""
        Int32 i = 0
        while i < 1
        {
            s = BridgeTarget.Greet( n )
            i = i + 1
        }
        ret s
    }
}

# [AOT-OK] §7.1 模板定义（单实例 Pick<int> 可绑定）
public class TplOne extends Object
{
    public static T Pick<T>( T a )
    {
        ret a
    }
}

# [AOT-FAIL] 反向桥目标：方法体含 LoadConstString + 转换链
#（被调方在全局模式也尝试发射，因 String 成员/CastClass 等失败）
public class BridgeTarget extends Object
{
    public static String Greet( Int32 n )
    {
        ret "hi-" + n.toString()
    }
}

# [AOT-OK] 抛出方：Throw 枚举（value 桥 op 12 停靠）
public class Throwing extends Object
{
    public static Int32 BoomAt( Int32 v ) throws
    {
        if v > 0
        {
            throw FErr.Boom
        }
        ret 7
    }
}

# ────────────────────────────────────────────────────────────
# [AOT-FAIL] 无法实现特性组（导出期 failed → 回退 CVM 解释执行）
# ────────────────────────────────────────────────────────────

public class FailMath extends Object
{
    # [AOT-FAIL] §7.1 多实例模板：PickAny 在本模块有 <int> 与 <double>
    # 两种实例化（见下方 MultiTplInt/MultiTplDbl 两个独立调用方）——
    # 定义级 IRMethod 只有一份，无单实例绑定 → 定义与全部调用方
    # 一并 failed 回退 CVM（同方法体内两实例化不触发判定）
    public static Int32 MultiTplInt( Int32 a )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            r = TplAny.PickAny<int>( a )
            i = i + 1
        }
        ret r
    }

    public static Int32 MultiTplDbl( Int32 a )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            r = TplAny.PickAny<double>( a ) as Int32
            i = i + 1
        }
        ret r
    }

    # [AOT-FAIL] §3.3 引用成员访问：data 的 String 成员（kind=2 槽）
    # 无引用桥 → 成员读写处 Fail，方法整体回退解释器
    public static String RefMember( FTagged t )
    {
        String s = ""
        Int32 i = 0
        while i < 1
        {
            t.tag = "x"
            t.v = 1.5
            s = t.tag + t.v.toString()
            i = i + 1
        }
        ret s
    }

    # [AOT-FAIL] §7.6a 边界：Function 形参跨方法流入（无方法内
    # 数据流来源）→ 间接 CallClosure 无签名 → failed 回退。
    # 直接 reason 是 if v == null 生成的 BrNotNull 无发射翻译
    #（null 快速判断 peephole op——发射器未覆盖即 Fail）
    public static String FuncParam( Function f )
    {
        String s = ""
        Int32 i = 0
        while i < 1
        {
            var v = f( 2, 3 )
            if v == null
            {
                s = "null"
            }
            else
            {
                s = "param=" + v.toString()
            }
            i = i + 1
        }
        ret s
    }

    # [AOT-FAIL] §3.3 局部数组声明：`Int32[] a = Array<Int32>.create(n)`
    # 的局部槽类型是模板数组 Core.Array<T><Int32>——T#0 无单实例绑定
    #（Array<T> 是模板类，局部槽走 T 解析；参数槽数组经
    # TryResolveArrayType 通道正常 ok，见 OkMath.ArraySum）
    public static Int32 LocalArray( Int32 n )
    {
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            Int32[] a = Array<Int32>.create( n )
            r = a[1]
            i = i + 1
        }
        ret r
    }

    # [AOT-FAIL] §7.6a 边界①反例：方法引用声明在 while 块外、调用
    # 在块内——同块数据流断流，Origin 丢失 → CallClosure 无签名
    # → failed 回退（对照 OkMath.IndirectRef 同块形态 ok）
    public static String FuncCrossBlock( Int32 v )
    {
        var d = FNum( v )
        var b = d.bump
        Int32 r = 0
        Int32 i = 0
        while i < 1
        {
            FBox.g = b( 5 )
            r = d.m_val
            i = i + 1
        }
        ret "cross=" + r.toString()
    }
}

# [AOT-FAIL] 多实例模板定义（<int> + <double> 双实例化）
public class TplAny extends Object
{
    public static T PickAny<T>( T a )
    {
        ret a
    }
}

# ────────────────────────────────────────────────────────────
# 入口：OK 组与 FAIL 组全部执行（FAIL 组经回退解释执行，
# 输出与 AOT:false 态逐字节一致 —— 由两态对拍验证）
# ────────────────────────────────────────────────────────────

FullAotProbe
{
    static _main_()
    {
        # ---- [AOT-OK] 组 ----
        Console.println( "arith=" + OkMath.Arith( 10, 3 ).toString() )
        label c1
        {
            try
            {
                OkMath.CheckedAdd( 2000000000, 2000000000 )
            }
            catch
            {
                Console.println( "checked=overflow" )
            }
        }
        Console.println( "checkedSafe=" + OkMath.CheckedAdd( 100, 200 ).toString() )
        Console.println( "localCatch=" + OkMath.LocalCatch( 1 ).toString() )
        Console.println( "strCat=" + OkMath.StrCat( 9 ) )
        Console.println( "staticField=" + OkMath.StaticField( 30 ).toString() )
        Console.println( "objectBump=" + OkMath.ObjectBump( 5 ).toString() )
        Int32[] arr = Array<Int32>.create( 100 )
        Console.println( "arraySum=" + OkMath.ArraySum( arr, 100 ).toString() )

        FVec2 v = new()
        v.x = 1.5
        v.y = 2.5
        Console.println( "structScale=" + OkMath.StructScale( v, 2.0 ).toString() )
        Console.println( "structAfter=" + v.x.toString() + "," + v.y.toString() )

        FVec2 p = OkMath.StructMake( 3.5, 4.5 )
        Console.println( "structMake=" + ( p.x + p.y ).toString() )
        Console.println( "templatePick=" + OkMath.TemplatePick( 42 ).toString() )
        Console.println( OkMath.ClosureShare( 5 ) )
        Console.println( OkMath.IndirectRef( 1 ) )
        Console.println( "refBinary=" + OkMath.RefBinary( 4 ) )
        Console.println( "reverseBridge=" + OkMath.ReverseBridge( 8 ) )

        # ---- [AOT-FAIL] 组（回退解释执行，输出正确性不受影响） ----
        Console.println( "multiTplInt=" + FailMath.MultiTplInt( 10 ).toString() )
        Console.println( "multiTplDbl=" + FailMath.MultiTplDbl( 10 ).toString() )
        Console.println( "localArray=" + FailMath.LocalArray( 8 ).toString() )
        FTagged t = new()
        Console.println( "refMember=" + FailMath.RefMember( t ) )
        Console.println( "funcParam=" + FailMath.FuncParam( OkMath.StaticAdd ) )
        Console.println( FailMath.FuncCrossBlock( 1 ) )

        Console.println( "done" )
    }
}
