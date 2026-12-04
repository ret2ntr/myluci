"""Build the touchscreen character index from ICU Han-Latin using the system uconv."""
from collections import defaultdict
import json
from pathlib import Path
import re
import subprocess
import unicodedata

# Common names, network terms and everyday characters appear on early pages.
# A character and its traditional form stay close together when both readings match.
common = (
    '我的家网络热点无线宽带路由器连接信号移动电信联通手机电脑共享随身'
    '一二三四五六七八九十零百千大小里外室内楼上下客厅书房卧主次厨房阳台'
    '个人密码名称空间天空星月日光风雨水山海花树春夏秋冬平安快乐福爱'
    '你好他们她它我们有在是和不为中国北京上海广东深圳广州重庆成都武汉西安'
    '家庭公司办公学校大学宿舍酒店旅行访友专用测试备用店铺咖啡游戏影音'
    '东南西北新旧高低前后左右黑白红蓝绿色金银龙猫狗鸟鱼李王张陈刘赵黄周'
    '林吴徐孙朱马胡郭何高郑梁谢宋唐许韩冯邓曹彭苏罗杨路长重行银行音乐'
)
extra_readings = {
    'chong':'重', 'zhong':'重', 'le':'乐樂', 'yue':'乐樂', 'hang':'行', 'xing':'行',
    'zhang':'长長', 'chang':'长長', 'xia':'厦廈', 'sha':'厦廈', 'zhao':'朝', 'chao':'朝',
    'ceng':'曾', 'zeng':'曾', 'dan':'单單', 'shan':'单單', 'jie':'解', 'xie':'解',
    'di':'地的', 'de':'的地得', 'dei':'得', 'du':'都', 'dou':'都', 'shu':'数數', 'shuo':'数數',
}

def transform(chars, name):
    data = '\n'.join(chars) + '\n'
    text = subprocess.check_output(['uconv','-x',name],input=data.encode()).decode()
    return text.splitlines()

def syllable(raw):
    # Keep the distinction between lu and lü while accepting a plain Latin keyboard.
    marked = unicodedata.normalize('NFD', raw).replace('u\u0308','v')
    plain = ''.join(c for c in marked if unicodedata.category(c) != 'Mn').lower()
    return plain if re.fullmatch('[a-z]+', plain) else ''

def gb_order(ch):
    try:
        code = ch.encode('gb2312')
    except UnicodeEncodeError:
        return (2, ord(ch))
    return (0 if 0xb0 <= code[0] <= 0xd7 else 1, int.from_bytes(code, 'big'))

chars = [chr(k) for a,b in [(0x3400,0x4dbf),(0x4e00,0x9fff)] for k in range(a,b+1)]
readings = dict(zip(chars, map(syllable, transform(chars,'Han-Latin')),strict=True))
traditional = dict(zip(chars, transform(chars,'Simplified-Traditional'),strict=True))
index = defaultdict(dict)
for ch in dict.fromkeys(common+''.join(sorted(chars,key=gb_order))):
    reading = readings[ch]
    if not reading:
        continue
    index[reading][ch] = None
    alt = traditional[ch]
    if readings.get(alt) == reading:
        index[reading][alt] = None
for reading, extra in extra_readings.items():
    for ch in reversed(extra):
        if ch not in index[reading]:
            index[reading] = {ch:None, **index[reading]}

result = {reading:''.join(chars) for reading,chars in sorted(index.items())}
target = Path(__file__).resolve().parents[1] / 'app' / 'lib' / 'pinyin' / 'characters.json'
target.write_text(
    json.dumps(result, ensure_ascii=False, separators=(',',':'))+'\n', encoding='utf-8')
