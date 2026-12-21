# Генератор списку рецептів: штучна гра (packed.pak) + справжні рецепти й патчі FU (.pak з Workshop) + наш мод
import os, sys, json, shutil, glob, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from pakpack import pack
MOD = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
ok = True
def check(n, c):
    global ok; ok &= bool(c); print(('OK  ' if c else 'FAIL'), n)
T = '/tmp/sbfake_gen'; shutil.rmtree(T, ignore_errors=True)
os.makedirs(T + '/assets'); os.makedirs(T + '/mods'); os.makedirs(T + '/ws/729480149'); os.makedirs(T + '/ws/111/sub')
van = {
 '/recipes/wiringstation/mechanics/drain.recipe': b'{"input":[{"item":"ironbar","count":2}],"output":{"item":"drain","count":1},"groups":["wiringstation","all"]}',
 '/recipes/craftingtable/tools/torch.recipe': b'// comment\n{ "input" : [ { "item" : "coalore", "count" : 1 }, /* x */ {"item":"plantfibre","count":1}, ], "output" : { "item" : "torch", "count" : 4 }, "groups" : [ "plain", "craftingtable", "all" ] }',
 '/recipes/money/pixelthing.recipe': b'{"input":[],"currencyInputs":{"money":50},"output":{"item":"pixelthing","count":1},"groups":["plain"]}',
 '/recipes/x/withparams.recipe': b'{"input":[{"name":"ironbar","count":1}],"output":{"name":"gun","count":1,"parameters":{"level":3}},"groups":["armory1"]}',
}
pack(T + '/assets/packed.pak', van, {})
fu, have_fu = {}, os.path.isdir('/tmp/fu/recipes')
for p in glob.glob('/tmp/fu/recipes/**/*', recursive=True):
    if os.path.isfile(p) and (p.endswith('.recipe') or p.endswith('.recipe.patch')):
        fu['/' + os.path.relpath(p, '/tmp/fu')] = open(p, 'rb').read()
pack(T + '/ws/729480149/contents.pak', fu, {'name': 'FrackinUniverse', 'priority': 1})
# мод-папка з патчем, що спершу тестує й міняє кількість (набір патчів)
os.makedirs(T + '/mods/mypatch/recipes/craftingtable/tools')
open(T + '/mods/mypatch/recipes/craftingtable/tools/torch.recipe.patch', 'w').write(
    '[[{"op":"test","path":"/output/count","value":99}],[{"op":"replace","path":"/output/count","value":6}]]')
shutil.copytree(MOD, T + '/mods/UltimateDrones')
spec = importlib.util.spec_from_file_location('gen', T + '/mods/UltimateDrones/make_recipe_index.py')
gen = importlib.util.module_from_spec(spec); spec.loader.exec_module(gen)
gen.build(T, T + '/ws', T + '/mods/UltimateDrones_Recipes', quiet=True)
d = json.load(open(T + '/mods/UltimateDrones_Recipes/smartdrones_recipes.json'))
meta = json.load(open(T + '/mods/UltimateDrones_Recipes/_metadata'))
by = {}
for r in d['recipes']: by.setdefault(r['o'], []).append(r)
fu_n = sum(1 for p in fu if p.endswith('.recipe'))
ours = len(glob.glob(MOD + '/recipes/*.recipe'))
check(f'рецептів {len(d["recipes"])} = 4 ванільних + {ours} наших + {fu_n} FU (FU є: {have_fu})', len(d['recipes']) == 4 + ours + fu_n and (fu_n > 7000 or not have_fu))
check(f'патч FU застосовано до ванільного drain: {by["drain"][0]["g"]}', not have_fu or 'powerstation1' in by['drain'][0]['g'])
check(f'коментарі, хвостова кома, набір патчів з test: {by["torch"]}', by['torch'][0]['c'] == 6 and by['torch'][0]['i'] == [['coalore', 1], ['plantfibre', 1]])
check(f'пікселі й параметри результату: {by["pixelthing"][0].get("m")}, {by["gun"][0].get("p")}', by['pixelthing'][0]['m'] == {'money': 50} and by['gun'][0]['p'] == {'level': 3})
check(f'наші рецепти в списку: smartcraftterminal {bool(by.get("smartcraftterminal"))}', by.get('smartcraftterminal'))
check(f'окремий мод з пріоритетом після інших: {meta["name"]}, {meta["priority"]}', meta['name'] == 'UltimateDrones_Recipes' and meta['priority'] > 1000)
# повторний запуск не підхоплює власний вивід
gen.build(T, T + '/ws', T + '/mods/UltimateDrones_Recipes', quiet=True)
d2 = json.load(open(T + '/mods/UltimateDrones_Recipes/smartdrones_recipes.json'))
check('повторний запуск дає той самий список', len(d2['recipes']) == len(d['recipes']))
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
