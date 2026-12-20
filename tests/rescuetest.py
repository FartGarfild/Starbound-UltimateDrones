# Речі зникаючих дронів переносяться до гравця
import os
os.chdir(os.path.dirname(os.path.abspath(__file__)))
def load(fn):
    ns = {'__file__': os.path.abspath(fn)}
    exec(open(fn).read().split('\nif __name__')[0], ns); return ns
sim = load('runall.py')['sim']
K = ['cargoAtBreak', 'killedCargo', 'dropsAtPlayer', 'dropsElsewhere', 'aliveAfterHomeGone']
def dock_broken():
    # гравець стоїть біля станції (у сімуляції станція в (300,150)) і розбирає її
    return sim('sim_combo.lua', 'dock', 'smartdronedock', 25, W=1024, extra='RESCUE = { player = { 515, 151 }, killOne = true }', keys=K)
def dock_noplayer():
    return sim('sim_combo.lua', 'dock', 'smartdronedock', 25, W=1024, extra='RESCUE = { }', keys=K)
if __name__ == '__main__':
    print(dock_broken()); print(dock_noplayer())
