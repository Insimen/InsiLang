#!/usr/bin/env python3
"""Independent task-group model with serial scheduling and exact tokens."""
import random
import runpy
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command
Table=runpy.run_path(str(Path(__file__).with_name("test-cooperative-oracle.py")))["Table"]
INT_MIN=-(2**63)
INT_MAX=2**63-1
RADIX=257

class Group:
    def __init__(self,scheduler,capacity):
        self.scheduler=scheduler
        self.capacity=capacity
        self.members=[]
        self.sealed=False

def decode(snapshot):
    if not 0<=snapshot<2*RADIX**4:
        return None
    counts=[(snapshot//RADIX**i)%RADIX for i in range(4)]
    if sum(counts)>256:
        return None
    return counts+[snapshot//RADIX**4]

def ready(snapshot):
    parts=decode(snapshot)
    if parts is None or parts[3]:
        return -1
    return int(parts[0]==0 and parts[4]==1)

class Oracle:
    def __init__(self,label):
        self.label=label
        self.tables={}
        self.groups={}
        self.trace=[]
        self.results=[]

    def snapshot(self,group):
        table=self.tables[group.scheduler]
        counts=[0,0,0,0]
        for token in group.members:
            index=table.lookup(token)
            state=table.rows[index][1] if index is not None else -1
            if state<1: counts[3]+=1
            elif state==5: counts[1]+=1
            elif state==6: counts[2]+=1
            else: counts[0]+=1
        return sum(c*RADIX**i for i,c in enumerate(counts))+int(group.sealed)*RADIX**4

    def execute(self,code,base,a,b):
        if code==0:
            if not 1<=a<=256 or not 0<=base<=65536-5-3*a or base in self.tables:
                return -1
            self.tables[base]=Table(a)
            return 1
        if code<12:
            return self.tables[base].execute(code,a,b) if base in self.tables else -1
        if code==12:
            if a not in self.tables or not 1<=b<=len(self.tables[a].rows) or not 0<=base<=65536-5-b or base in self.groups:
                return -1
            if not (base+5+b<=a or a+5+3*len(self.tables[a].rows)<=base):
                return -1
            self.groups[base]=Group(a,b)
            return 1
        if code==13:
            return 5+a if 1<=a<=256 else -1
        if code>=21:
            if code==26: return ready(a)
            parts=decode(a)
            return parts[code-21] if parts is not None else -1
        if base not in self.groups:
            return -1
        group=self.groups[base]
        table=self.tables[group.scheduler]
        if code==14:
            if group.sealed or table.lookup(a) is None or a in group.members:
                return -1
            if len(group.members)==group.capacity:
                return 0
            group.members.append(a)
            return 1
        if code==15:
            group.sealed=True
            return 1
        if code==16:
            return len(group.members)
        if code==17:
            return group.members[a] if 0<=a<len(group.members) else -1
        if code==18:
            return self.snapshot(group)
        if code==19:
            return ready(self.snapshot(group))
        if code==20:
            if a not in (0,1) or (a==0 and ready(self.snapshot(group))!=1):
                return -1
            group.members=[]
            group.sealed=False
            return 1
        raise AssertionError("unknown command")

    def add(self,code,base=0,a=0,b=0):
        self.trace.append((code,base,a,b))
        result=self.execute(code,base,a,b)
        self.results.append(result)
        return result

    def inspect(self,base):
        snapshot=self.add(18,base)
        self.add(19,base)
        for code in range(21,27):
            self.add(code,base,snapshot)

    def data(self):
        return b"".join(struct.pack(">Bqqq",*item) for item in self.trace)

    def expected(self):
        return "".join(f"{value}\n" for value in self.results).encode()

def corpus():
    cases=[]
    o=Oracle("ordinary group, full/duplicate, stale and reset")
    sched,group=0,100
    o.add(0,sched,3);o.add(12,group,sched,2);o.add(12,group,sched,1)
    o.inspect(group);o.add(20,group,0)
    a=o.add(1,sched);b=o.add(1,sched);c=o.add(1,sched)
    o.add(14,group,a);o.add(14,group,a);o.add(14,group,b);o.add(14,group,c)
    o.add(16,group);o.add(17,group,0);o.add(17,group,1);o.add(17,group,2)
    o.add(15,group);o.add(15,group);o.add(14,group,c);o.inspect(group)
    o.add(2,sched);o.add(7,sched,a);o.add(9,sched,b);o.inspect(group)
    o.add(20,group,0);o.inspect(group);o.add(3,sched,a);o.add(3,sched,b)
    o.add(14,group,a);o.add(14,group,b);o.add(15,group)
    o.add(10,sched,a);replacement=o.add(1,sched);o.inspect(group)
    o.add(20,group,0);o.add(20,group,1);o.inspect(group)
    o.add(14,group,replacement);o.add(14,group,a);o.add(14,group,c)
    o.add(15,group);o.inspect(group)
    o.add(20,group,1);o.add(15,group);o.inspect(group);o.add(20,group,0)
    cases.append(o)

    o=Oracle("invalid and signed extrema")
    for cap in (INT_MIN,-1,0,1,256,257,INT_MAX):o.add(13,0,cap)
    for base in (INT_MIN,-1,65532,65536,INT_MAX):
        for code in range(14,21):o.add(code,base,INT_MAX)
        o.add(12,base,0,1)
    o.add(0,0,256)
    for base in (0,1,772,65276,65535,INT_MAX):o.add(12,base,0,256)
    for cap in (INT_MIN,0,257,INT_MAX):o.add(12,1000,0,cap)
    o.add(12,65275,0,256);o.add(12,65275,0,256)
    for meta in (INT_MIN,-1,0,1,256,257,258,256*RADIX+1,256*RADIX+2,
                 RADIX**3,RADIX**4,2*RADIX**4-1,2*RADIX**4,INT_MAX):
        for code in range(21,27):o.add(code,0,meta)
    for token in (INT_MIN,-1,0,1,255,256,257,INT_MAX):o.add(14,65275,token)
    for value in (INT_MIN,-1,0,1,2,INT_MAX):o.add(20,65275,value)
    for index in (INT_MIN,-1,0,256,INT_MAX):o.add(17,65275,index)
    cases.append(o)

    for size in (1,2,8,32,128,256):
        for seed in range(4):
            rng=random.Random(size*1000+seed)
            o=Oracle(("random",size,seed))
            configs=((0,1024),(4096,5120))
            history={sched:[] for sched,group in configs}
            for sched,group in configs:o.add(0,sched,size);o.add(12,group,sched,max(1,size//2))
            for _ in range(850):
                sched,group=rng.choice(configs)
                table=o.tables[sched]
                ref=o.groups[group]
                code=rng.choice(list(range(1,12))+[14,14,15,16,17,18,19,20])
                if code==1:
                    token=o.add(1,sched)
                    if token>0:history[sched].append(token)
                elif code==2:o.add(code,sched)
                elif code==11:o.add(code,sched,rng.choice([table.now,max(0,table.now-1),min(INT_MAX,table.now+10),INT_MAX]))
                elif code<12:
                    pool=history[sched]+[table.active,0,-1,INT_MIN,INT_MAX]
                    token=table.active if table.active and code in (4,5,6,7,9) and rng.randrange(2) else rng.choice(pool)
                    o.add(code,sched,token,rng.choice([-1,table.now,min(INT_MAX,table.now+10),INT_MAX]))
                elif code==14:o.add(code,group,rng.choice(history[sched]+[0,-1,INT_MAX]))
                elif code==17:o.add(code,group,rng.choice([-1,0,len(ref.members),max(0,len(ref.members)-1),INT_MAX]))
                elif code==20:o.add(code,group,rng.choice([-1,0,0,1,2]))
                else:o.add(code,group)
            for sched,group in configs:o.inspect(group)
            cases.append(o)
    return cases

def main():
    command,in_process=oracle_command(sys.argv[1:])
    cases=corpus()
    checked=0
    for case,result in zip(cases,invoke_cases(command,[case.data() for case in cases],in_process=in_process)):
        expected=case.expected()
        if (result.returncode,result.stdout,result.stderr)!=(0,expected,b""):
            got=result.stdout.splitlines()
            want=expected.splitlines()
            for i,(actual,expected_line) in enumerate(zip(got,want)):
                if actual!=expected_line:
                    raise AssertionError((case.label,i,case.trace[i],actual,expected_line))
            raise AssertionError((case.label,result.returncode,result.stderr,len(got),len(want)))
        checked+=len(case.trace)
    if checked!=sum(len(case.trace) for case in cases):
        raise AssertionError("Incomplete task group oracle.")
    print(f"PASS: {checked} independent scheduler/group operations across {len(cases)} transcripts.")

if __name__=="__main__":
    main()
