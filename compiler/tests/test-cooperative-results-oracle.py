#!/usr/bin/env python3
"""Independent portable scheduler/result mailbox behavioral oracle."""
import random
import runpy
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

# Reuse the prior independently tested Python scheduler reference, not
# the production library. Result semantics below have a separate model.
Table=runpy.run_path(str(Path(__file__).with_name("test-cooperative-oracle.py")))["Table"]
INT_MIN=-(2**63)
INT_MAX=2**63-1

class Mailbox:
    def __init__(self,scheduler,capacity):
        self.scheduler=scheduler
        self.capacity=capacity
        self.results={}

class Oracle:
    def __init__(self,label):
        self.label=label
        self.tables={}
        self.mailboxes={}
        self.memory={}
        self.trace=[]
        self.results=[]

    def execute(self,code,base,a,b):
        if code==0:
            if not 1<=a<=256 or not 0<=base<=65536-5-3*a or base in self.tables or self.memory.get(base,0):
                return -1
            self.tables[base]=Table(a)
            return 1
        if code<12 or code==21:
            if base not in self.tables:
                return -1
            return self.tables[base].execute(12 if code==21 else code,a,b)
        if code==18:
            return 3+2*a if 1<=a<=256 else -1
        if code==19:
            return self.memory.get(base,0)
        if code==20:
            self.memory[base]=a
            return a
        if code==12:
            if a not in self.tables:
                return -1
            capacity=len(self.tables[a].rows)
            if not 0<=base<=65536-3-2*capacity or base in self.mailboxes or self.memory.get(base,0):
                return -1
            if not (base+3+2*capacity<=a or a+5+3*capacity<=base):
                return -1
            self.mailboxes[base]=Mailbox(a,capacity)
            return 1
        if base not in self.mailboxes:
            return -1
        box=self.mailboxes[base]
        table=self.tables[box.scheduler]
        index=table.lookup(a)
        if index is None:
            return -1
        state=table.rows[index][1]
        status=int(state==5 and a in box.results)
        if code==13:
            return status
        if code==14:
            result=table.execute(7,a,0)
            if result==1:
                box.results[a]=b
            return result
        if code in (15,16):
            if not 0<=b<=65535 or base<=b<base+3+2*box.capacity or box.scheduler<=b<box.scheduler+5+3*box.capacity:
                return -1
            if status==1:
                self.memory[b]=box.results[a]
                if code==16:
                    del box.results[a]
            return status
        if code==17:
            if b not in (0,1) or (status and b==0):
                return -1
            result=table.execute(10,a,0)
            if result==1:
                box.results.pop(a,None)
            return result
        raise AssertionError("unknown operation")

    def add(self,code,base=0,a=0,b=0):
        self.trace.append((code,base,a,b))
        result=self.execute(code,base,a,b)
        self.results.append(result)
        return result

    def data(self):
        return b"".join(struct.pack(">Bqqq",*item) for item in self.trace)

    def expected(self):
        return "".join(f"{value}\n" for value in self.results).encode()

def corpus():
    cases=[]
    o=Oracle("signed results, pending/terminal/cancel, stale tokens")
    sched,box,out=10,100,99
    o.add(0,sched,3);o.add(12,box,sched);o.add(12,box,sched)
    tokens=[o.add(1,sched) for _ in range(3)]
    o.add(20,out,123)
    o.add(13,box,tokens[0]);o.add(15,box,tokens[0],out);o.add(19,out)
    o.add(14,box,tokens[0],1);o.add(2,sched)
    o.add(14,box,tokens[0],INT_MIN);o.add(13,box,tokens[0])
    o.add(14,box,tokens[0],INT_MAX);o.add(17,box,tokens[0],0)
    for target in (INT_MIN,-1,0,sched,sched+13,box,box+8,65536,INT_MAX):
        o.add(16,box,tokens[0],target);o.add(13,box,tokens[0])
    o.add(15,box,tokens[0],out);o.add(19,out);o.add(13,box,tokens[0])
    o.add(16,box,tokens[0],out);o.add(19,out);o.add(13,box,tokens[0])
    o.add(20,out,42);o.add(16,box,tokens[0],out);o.add(19,out)
    o.add(17,box,tokens[0],0);o.add(13,box,tokens[0])
    reused=o.add(1,sched);o.add(13,box,reused);o.add(13,box,tokens[0])
    o.add(2,sched);o.add(7,sched,tokens[1]);o.add(13,box,tokens[1])
    o.add(17,box,tokens[1],0);o.add(9,sched,tokens[2]);o.add(13,box,tokens[2]);o.add(17,box,tokens[2],0)
    o.add(2,sched);o.add(14,box,reused,INT_MAX)
    for discard in (INT_MIN,-1,2,INT_MAX):o.add(17,box,reused,discard);o.add(13,box,reused)
    o.add(17,box,reused,1);o.add(13,box,reused)
    # Even a caller bypassing coordinated reap cannot expose stale data.
    t=o.add(1,sched);o.add(2,sched);o.add(14,box,t,777);o.add(10,sched,t)
    replacement=o.add(1,sched);o.add(13,box,t);o.add(13,box,replacement)
    o.add(2,sched);o.add(14,box,replacement,-1);o.add(16,box,replacement,out);o.add(19,out)
    cases.append(o)

    o=Oracle("capacity and range guards")
    for capacity in (INT_MIN,-1,0,1,2,256,257,INT_MAX):o.add(18,0,capacity)
    for base in (INT_MIN,-1,65534,65536,INT_MAX):
        o.add(12,base,0);o.add(13,base,256);o.add(14,base,256,1)
        for code in (15,16,17):o.add(code,base,256,INT_MAX)
    o.add(0,0,256)
    for base in (0,1,772,65022,65535,INT_MAX):o.add(12,base,0)
    o.add(20,65021,99);o.add(12,65021,0);o.add(20,65021,0)
    o.add(12,65021,0);o.add(12,65021,0)
    cases.append(o)

    for size in (1,2,8,32,128,256):
        for seed in range(5):
            rng=random.Random(size*1000+seed)
            o=Oracle(("random",size,seed))
            configs=((0,1024,2048),(4096,5120,6144))
            histories={sched:[] for sched,box,out in configs}
            for sched,box,out in configs:o.add(0,sched,size);o.add(12,box,sched);o.add(20,out,99)
            for _ in range(900):
                sched,box,out=rng.choice(configs)
                table=o.tables[sched]
                code=rng.randrange(1,18)
                if code==1:
                    t=o.add(1,sched)
                    if t>0:histories[sched].append(t)
                elif code==2:o.add(2,sched)
                elif code==11:o.add(11,sched,rng.choice([table.now,max(0,table.now-1),min(INT_MAX,table.now+10),INT_MAX]))
                elif code==12:o.add(12,box,sched)
                else:
                    pool=histories[sched]+[table.active,0,-1,INT_MIN,INT_MAX]
                    token=table.active if table.active and code in (4,5,6,7,9,14) and rng.randrange(2) else rng.choice(pool)
                    if code<12:
                        deadline=rng.choice([-1,table.now,min(INT_MAX,table.now+1),INT_MAX])
                        o.add(code,sched,token,deadline)
                    elif code==13:o.add(code,box,token)
                    elif code==14:o.add(code,box,token,rng.choice([INT_MIN,INT_MAX,0,-1,rng.randint(INT_MIN,INT_MAX)]))
                    elif code in (15,16):
                        target=rng.choice([out,out,out,box,sched,-1,65536,INT_MAX])
                        o.add(code,box,token,target);o.add(19,out)
                    elif code==17:o.add(code,box,token,rng.choice([0,0,1,2,-1]))
            for sched,box,out in configs:
                for t in histories[sched][-32:]:o.add(13,box,t);o.add(3,sched,t)
                o.add(19,out)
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
        raise AssertionError("Incomplete task result oracle.")
    print(f"PASS: {checked} independent scheduler/result operations across {len(cases)} transcripts.")

if __name__=="__main__":
    main()
