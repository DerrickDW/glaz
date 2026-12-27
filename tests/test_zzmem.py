from glasses import Glasses
from test_services import lua
def test_mem(tmp_path):
    g = Glasses("frame", tmp_path); g.start(); g.advance(1)
    print("MEM", lua(g, "collectgarbage('collect') return collectgarbage('count')"))
    g.stop()
