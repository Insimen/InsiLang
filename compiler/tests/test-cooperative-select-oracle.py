#!/usr/bin/env python3
"""Independent caller-polled readiness model; no task execution or host I/O."""
import random
import runpy
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command
BaseOracle=runpy.run_path(str(Path(__file__).with_name("test-cooperative-results-oracle.py")))["Oracle"]
MIN=-(2**63)
MAX=2**63-1

class Selector:
    def __init__(self,capacity):
        self.capacity=capacity
        self.watches=[]
        self.cursor=-1

class Oracle(BaseOracle):
    def __init__(self,label):
        super().__init__(label)
        self.selectors={}

    def disjoint(self,base,target,words):
        width=4+3*self.selectors[base].capacity
        return base+width<=target or target+words<=base

    def status(self,watch):
        kind,target,token=watch
        if kind==3:
            if target not in self.mailboxes:return -1
            box=self.mailboxes[target]
            table=self.tables[box.scheduler]
            index=table.lookup(token)
            return -1 if index is None else int(table.rows[index][1]==5 and token in box.results)
        if target not in self.tables:return -1
        table=self.tables[target]
        index=table.lookup(token)
        if index is None:return -1
        state=table.rows[index][1]
        return int(state==1) if kind==1 else int(state in (5,6))

    def execute(self,code,base,a,b):
        if code<22:return super().execute(code,base,a,b)
        if code==35:return 4+3*a if 1<=a<=256 else -1
        if code==22:
            if not 1<=a<=256 or not 0<=base<=65536-4-3*a or base in self.selectors or self.memory.get(base,0):
                return -1
            self.selectors[base]=Selector(a);return 1
        if base not in self.selectors:return -1
        s=self.selectors[base]
        if code in (23,24,25):
            kind=code-22
            watch=(kind,a,b)
            if self.status(watch)<0:return -1
            if kind==3:
                box=self.mailboxes[a];sched=box.scheduler
                if not self.disjoint(base,a,3+2*box.capacity) or not self.disjoint(base,sched,5+3*box.capacity):
                    return -1
            else:
                if not self.disjoint(base,a,5+3*len(self.tables[a].rows)):return -1
            if watch in s.watches:return -1
            if len(s.watches)==s.capacity:return 0
            s.watches.append(watch);return len(s.watches)
        if code==26:return len(s.watches)
        if code in (27,28,29,30):
            if not 1<=a<=len(s.watches):return -1
            watch=s.watches[a-1]
            return self.status(watch) if code==30 else watch[code-27]
        if code==31:return sum(self.status(w)==1 for w in s.watches)
        if code==32:return sum(self.status(w)<0 for w in s.watches)
        if code==33:
            for step in range(1,len(s.watches)+1):
                index=(s.cursor+step)%len(s.watches)
                if self.status(s.watches[index])==1:
                    s.cursor=index;return index+1
            return -2 if any(self.status(w)<0 for w in s.watches) else 0
        if code==34:
            s.watches=[];s.cursor=-1;return 1
        raise AssertionError("unknown selector operation")

def corpus():
    cases=[]
    o=Oracle("cross-table fairness, nonconsumption, stale and reset")
    s1,s2,m1,m2,select,out=0,100,200,300,400,500
    o.add(0,s1,3);o.add(0,s2,2);o.add(12,m1,s1);o.add(12,m2,s2);o.add(22,select,6)
    a=o.add(1,s1);b=o.add(1,s1);c=o.add(1,s2)
    w1=o.add(23,select,s1,a);w2=o.add(23,select,s2,c)
    w3=o.add(24,select,s1,a);w4=o.add(25,select,m1,a)
    w5=o.add(25,select,m2,c);w6=o.add(23,select,s1,b)
    o.add(23,select,s1,a);o.add(24,select,s1,b)
    for watch in range(1,7):
        for code in (27,28,29,30):o.add(code,select,watch)
    for _ in range(8):o.add(33,select)
    o.add(2,s1);o.add(14,m1,a,MIN)
    o.add(2,s2);o.add(14,m2,c,MAX)
    for _ in range(12):o.add(33,select)
    o.add(13,m1,a);o.add(13,m2,c);o.add(31,select);o.add(32,select)
    o.add(16,m1,a,out);o.add(19,out);o.add(30,select,w4)
    o.add(17,m1,a,0);o.add(30,select,w3);o.add(32,select)
    o.add(16,m2,c,out);o.add(17,m2,c,0)
    o.add(9,s1,b);o.add(33,select);o.add(32,select);o.add(10,s1,b)
    o.add(33,select);o.add(34,select);o.add(33,select)
    replacement=o.add(1,s1);o.add(23,select,s1,a);o.add(23,select,s1,replacement)
    o.add(33,select);o.add(34,select);o.add(26,select)
    cases.append(o)

    o=Oracle("bounds and invalid watch handles")
    for cap in (MIN,-1,0,1,256,257,MAX):o.add(35,0,cap)
    for base in (MIN,-1,65533,65536,MAX):
        o.add(22,base,1)
        for code in range(23,35):o.add(code,base,MAX,MIN)
    o.add(0,0,2);o.add(12,100,0);o.add(22,64764,256);o.add(22,64764,256)
    t=o.add(1,0)
    for target in (MIN,-1,1,65536,MAX):
        for code in (23,24,25):o.add(code,64764,target,t)
    for token in (MIN,-1,0,1,255,257,MAX):o.add(23,64764,0,token)
    o.add(23,64764,0,t)
    for index in (MIN,-1,0,2,256,MAX):
        for code in (27,28,29,30):o.add(code,64764,index)
    o.add(33,64764);o.add(34,64764)
    cases.append(o)

    for size in (1,2,8,32,128,256):
        for seed in range(4):
            rng=random.Random(size*1000+seed)
            o=Oracle(("random",size,seed))
            configs=((0,1024,2048),(4096,5120,6144))
            history={s:[] for s,m,out in configs}
            pick=8192
            for sched,mailbox,out in configs:
                o.add(0,sched,size);o.add(12,mailbox,sched);o.add(20,out,123)
            o.add(22,pick,min(256,2*size))
            for _ in range(850):
                sched,mailbox,out=rng.choice(configs)
                table=o.tables[sched];selector=o.selectors[pick]
                code=rng.choice(list(range(1,12))+[13,14,15,16,17,23,24,25,26,27,28,29,30,31,32,33,33,34])
                if code==1:
                    token=o.add(1,sched)
                    if token>0:history[sched].append(token)
                elif code==2:o.add(2,sched)
                elif code==11:o.add(11,sched,rng.choice([table.now,max(0,table.now-1),min(MAX,table.now+10),MAX]))
                elif code<12:
                    pool=history[sched]+[table.active,0,-1,MIN,MAX]
                    token=table.active if table.active and code in (4,5,6,7,9) and rng.randrange(2) else rng.choice(pool)
                    o.add(code,sched,token,rng.choice([-1,table.now,min(MAX,table.now+10),MAX]))
                elif code<18:
                    pool=history[sched]+[table.active,0,-1,MIN,MAX]
                    token=table.active if table.active and code==14 and rng.randrange(2) else rng.choice(pool)
                    if code==13:o.add(code,mailbox,token)
                    elif code==14:o.add(code,mailbox,token,rng.choice([MIN,MAX,0,-1]))
                    elif code in (15,16):o.add(code,mailbox,token,out);o.add(19,out)
                    else:o.add(code,mailbox,token,rng.choice([0,1,-1,2]))
                elif code in (23,24,25):o.add(code,pick,mailbox if code==25 else sched,rng.choice(history[sched]+[0,-1,MAX]))
                elif code in (27,28,29,30):o.add(code,pick,rng.choice([0,1,len(selector.watches),len(selector.watches)+1,MAX]))
                else:o.add(code,pick)
            for index in range(1,len(o.selectors[pick].watches)+1):
                o.add(30,pick,index)
            o.add(31,pick);o.add(32,pick);o.add(33,pick)
            cases.append(o)
    return cases

def main():
    command,in_process=oracle_command(sys.argv[1:])
    cases=corpus()
    checked=0
    for case,result in zip(cases,invoke_cases(command,[case.data() for case in cases],in_process=in_process)):
        expected=case.expected()
        if (result.returncode,result.stdout,result.stderr)!=(0,expected,b""):
            got=result.stdout.splitlines();want=expected.splitlines()
            for i,(a,b) in enumerate(zip(got,want)):
                if a!=b:raise AssertionError((case.label,i,case.trace[i],a,b))
            raise AssertionError((case.label,result.returncode,result.stderr,len(got),len(want)))
        checked+=len(case.trace)
    if checked!=sum(len(case.trace) for case in cases):raise AssertionError("Incomplete selector oracle.")
    print(f"PASS: {checked} independent scheduler/mailbox/selector operations across {len(cases)} transcripts.")

if __name__=="__main__":main()
