# SwitchPipeNegTest - 负例: case 多值分隔符只支持逗号(2026-12-22 起 | 不再作为分隔符)
#
# 预期: 编译失败(Front File 阶段即被拦截, MetaCore/IR/Export 跳过)
#   NodeStructParseCaseMultiValueSeparator x3
#     - case 1|2        (按位或 token 被当作分隔符的旧写法)
#     - case 1||2       (逻辑或 token)
#     - case is Dog|Cat (旧写法会被静默解析成「类型 Dog + 绑定变量 Cat」)
#   NodeStructParseCaseClassName x1
#     - case is Dog,Cat (is 形态不接受任何多值分隔符)
#   NodeStructParseType x1
#     - case 1,"a"      (逗号多值各元素类型必须相同)
#
# 合规写法(不在本负例内): case 1,2,3 / case "a","b" / case is Dog d
Project
{
    class Animal
    {
        name = "Animal"
    }
    class Dog extends Animal
    {
        dogName = "Dog"
    }
    class Cat extends Animal
    {
        catName = "Cat"
    }

    _main_()
    {
        int i = 2
        switch i
        {
            case 1|2{ }
            default{ }
        }

        int k = 3
        switch k
        {
            case 1||2{ }
            default{ }
        }

        int m = 4
        switch m
        {
            case 1,"a"{ }
            default{ }
        }

        Animal a = Cat()
        switch a
        {
            case is Dog|Cat{ }
            default{ }
        }

        Animal b = Cat()
        switch b
        {
            case is Dog,Cat{ }
            default{ }
        }
    }
    _before_()
    {
    }
}
