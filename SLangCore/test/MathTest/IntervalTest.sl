import Std;
import Math;

# Interval（区间算术）用例（v0.2 M3）：构造排序 / 四则 / 除零区间 / 交并 / 度量 / 有限性
class IntervalTest
{
    static Int32 pass = 0
    static Int32 fail = 0
    static Float64 nan = 0.0d

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            IntervalTest.pass = IntervalTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            IntervalTest.fail = IntervalTest.fail + 1
        }
    }

    static void thNum( string pName, Float64 pGot, Float64 pWant )
    {
        Float64 lvD = pGot - pWant
        if lvD < 0.0d
        {
            lvD = 0.0d - lvD
        }
        IntervalTest.th( pName, lvD < 0.0000001d )
    }

    static void fun()
    {
        Console.println( "===== Interval test =====" )
        IntervalTest.pass = 0
        IntervalTest.fail = 0

        # ── 构造与自动排序 ───────────────────────────────
        Interval lvA = Interval.mk( 3.0d, 1.0d )
        IntervalTest.thNum( "mk sorts lo", lvA.lo, 1.0d )
        IntervalTest.thNum( "mk sorts hi", lvA.hi, 3.0d )

        Interval lvP = Interval.point( 5.0d )
        IntervalTest.th( "point isPoint", lvP.isPoint() )
        IntervalTest.th( "non point isPoint", !lvA.isPoint() )

        # ── 四则 ─────────────────────────────────────────
        Interval lvX = Interval.mk( 1.0d, 2.0d )
        Interval lvY = Interval.mk( 3.0d, 4.0d )

        Interval lvAdd = Interval.add( lvX, lvY )
        IntervalTest.thNum( "add lo", lvAdd.lo, 4.0d )
        IntervalTest.thNum( "add hi", lvAdd.hi, 6.0d )

        Interval lvSub = Interval.sub( lvX, lvY )
        IntervalTest.thNum( "sub lo", lvSub.lo, -3.0d )
        IntervalTest.thNum( "sub hi", lvSub.hi, -1.0d )

        Interval lvM = Interval.mk( -1.0d, 2.0d )
        Interval lvMul = Interval.mul( lvX, lvM )
        IntervalTest.thNum( "mul lo", lvMul.lo, -2.0d )
        IntervalTest.thNum( "mul hi", lvMul.hi, 4.0d )

        Interval lvDiv = Interval.div( lvX, lvY )
        IntervalTest.thNum( "div lo", lvDiv.lo, 0.25d )
        IntervalTest.thNum( "div hi", lvDiv.hi, 0.6666666666666666d )

        Interval lvZero = Interval.mk( -1.0d, 1.0d )
        Interval lvDivZero = Interval.div( lvX, lvZero )
        IntervalTest.th( "div by interval containing zero -> null", lvDivZero == null )

        Interval lvScale = Interval.scale( lvX, 2.0d )
        IntervalTest.thNum( "scale hi", lvScale.hi, 4.0d )
        Interval lvScaleNeg = Interval.scale( lvX, -1.0d )
        IntervalTest.thNum( "scale negative sorts lo", lvScaleNeg.lo, -2.0d )
        IntervalTest.thNum( "scale negative sorts hi", lvScaleNeg.hi, -1.0d )

        # ── 关系 ─────────────────────────────────────────
        IntervalTest.th( "contains inside", Interval.contains( lvA, 2.0d ) )
        IntervalTest.th( "contains boundary", Interval.contains( lvA, 1.0d ) )
        IntervalTest.th( "contains outside", !Interval.contains( lvA, 3.5d ) )
        IntervalTest.th( "instance containsValue", lvA.containsValue( 2.0d ) )

        Interval lvInner = Interval.mk( 1.5d, 2.5d )
        IntervalTest.th( "containsInterval", Interval.containsInterval( lvA, lvInner ) )
        IntervalTest.th( "not containsInterval", !Interval.containsInterval( lvInner, lvA ) )

        Interval lvNoOverlap = Interval.mk( 10.0d, 20.0d )
        IntervalTest.th( "overlaps", Interval.overlaps( lvA, lvInner ) )
        IntervalTest.th( "not overlaps", !Interval.overlaps( lvA, lvNoOverlap ) )

        # ── 交集 / 外壳 ──────────────────────────────────
        Interval lvInter = Interval.intersect( lvA, lvInner )
        IntervalTest.thNum( "intersect lo", lvInter.lo, 1.5d )
        IntervalTest.thNum( "intersect hi", lvInter.hi, 2.5d )

        Interval lvEmpty = Interval.intersect( lvA, lvNoOverlap )
        IntervalTest.th( "intersect empty -> null", lvEmpty == null )

        Interval lvHull = Interval.hull( lvA, lvNoOverlap )
        IntervalTest.thNum( "hull lo", lvHull.lo, 1.0d )
        IntervalTest.thNum( "hull hi", lvHull.hi, 20.0d )

        # ── 度量 ─────────────────────────────────────────
        IntervalTest.thNum( "width static", Interval.width( lvA ), 2.0d )
        IntervalTest.thNum( "mid static", Interval.mid( lvA ), 2.0d )
        IntervalTest.thNum( "width instance", lvA.widthValue(), 2.0d )
        IntervalTest.thNum( "mid instance", lvA.midValue(), 2.0d )

        # ── 有限性（含 NaN 端点）─────────────────────────
        IntervalTest.th( "finite endpoints", lvA.isFinite() )

        label lvL
        {
            IntervalTest.nan = Mathd.sqrt( -1.0d )
        }
        catch lvEx
        {
            Console.println( "SKIP nan probe" )
        }

        Interval lvNan = Interval.mk( 0.0d, 1.0d )
        lvNan.hi = IntervalTest.nan
        IntervalTest.th( "nan endpoint not finite", !lvNan.isFinite() )

        Console.println( "  interval toString = " + lvA.toString() )
        Console.println( "Interval pass=" + IntervalTest.pass.toString() + " fail=" + IntervalTest.fail.toString() )
    }
}
