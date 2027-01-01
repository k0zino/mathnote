package cn.mathnote.ink

enum class Paper(val key: String, val label: String, val sheet: Int, val lines: Int?) {
    Plain("plain", "白纸", 0xffffffff.toInt(), null),
    Grid("grid", "白色方格", 0xffffffff.toInt(), 0xffcedcec.toInt()),
    Cream("creamGrid", "淡黄方格", 0xfffff6d7.toInt(), 0xffdfcfa5.toInt());

    companion object {
        fun decode(key: String, legacyGrid: Boolean): Paper =
            entries.firstOrNull { it.key == key } ?: if (legacyGrid) Grid else Plain
    }
}
