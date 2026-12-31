#!/usr/bin/env python3
"""Independent serial scheduler model; local synthetic transcripts only."""
import random
import struct
import sys
sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

INT_MIN=-(2**63)
INT_MAX=2**63-1
MAX_GENERATION=INT_MAX//256

class Table:
    def __init__(self,capacity):
        self.rows=[(0,0,0) for _ in range(capacity)]
        self.cursor=capacity-1
        self.now=0
        self.active=0

    def lookup(self,token):
        generation,index=divmod(token,256)
        if generation<1 or index>=len(self.rows):
            return None
        g,state,deadline=self.rows[index]
        if g!=generation or state==0:
            return None
        return index

    def change(self,index,state,deadline=0):
        g,_,_=self.rows[index]
        self.rows[index]=(g,state,deadline)

    def execute(self,code,a,b):
        if code==1:
            for index,(generation,state,_) in enumerate(self.rows):
                if state==0 and generation<MAX_GENERATION:
                    generation+=1
                    self.rows[index]=(generation,1,0)
                    return generation*256+index
            return 0
        if code==2:
            if self.active:
                return -1
            for step in range(1,len(self.rows)+1):
                index=(self.cursor+step)%len(self.rows)
                generation,state,_=self.rows[index]
                if state==1:
                    self.change(index,2)
                    self.cursor=index
                    self.active=generation*256+index
                    return self.active
            return 0
        if code==11:
            if a<self.now:
                return -1
            self.now=a
            ready=0
            for i,(_,state,deadline) in enumerate(self.rows):
                if state==4 and deadline<=a:
                    self.change(i,1)
                    ready+=1
            return ready
        if code==12:
            return self.now
        index=self.lookup(a)
        if index is None:
            return -1
        _,state,_=self.rows[index]
        if code==3:
            return state
        if code in (4,5,6,7):
            if state!=2 or self.active!=a or (code==6 and b<0):
                return -1
            self.active=0
            if code==4: self.change(index,1)
            elif code==5: self.change(index,3)
            elif code==7: self.change(index,5)
            elif b<=self.now: self.change(index,1)
            else: self.change(index,4,b)
            return 1
        if code==8 and state==3:
            self.change(index,1)
            return 1
        if code==9 and 1<=state<=4:
            self.change(index,6)
            if state==2: self.active=0
            return 1
        if code==10 and state in (5,6):
            self.change(index,0)
            return 1
        return -1

class Oracle:
    def __init__(self,label):
        self.label=label
        self.tables={}
        self.trace=[]
        self.results=[]

    def add(self,code,base=0,a=0,b=0):
        self.trace.append((code,base,a,b))
        if code==13:
            result=5+3*a if 1<=a<=256 else -1
        elif code==0:
            if not 1<=a<=256 or not 0<=base<=65536-5-3*a or base in self.tables:
                result=-1
            else:
                self.tables[base]=Table(a)
                result=1
        elif base not in self.tables:
            result=-1
        else:
            result=self.tables[base].execute(code,a,b)
        self.results.append(result)
        return result

    def data(self):
        return b"".join(struct.pack(">Bqqq",*item) for item in self.trace)

    def expected(self):
        return "".join(f"{value}\n" for value in self.results).encode()

def corpus():
    cases=[]
    o=Oracle("fairness, block/wake/timer/cancel/reap")
    o.add(0,0,4)
    tokens=[o.add(1) for _ in range(4)]
    o.add(1);o.add(0,0,4);o.add(2);o.add(2);o.add(4,0,tokens[0])
    o.add(2);o.add(5,0,tokens[1]);o.add(2);o.add(6,0,tokens[2],5)
    o.add(2);o.add(7,0,tokens[3]);o.add(2);o.add(9,0,tokens[0]);o.add(2)
    o.add(8,0,tokens[1]);o.add(11,0,4);o.add(2);o.add(7,0,tokens[1])
    o.add(11,0,5);o.add(2);o.add(7,0,tokens[2])
    for token in tokens: o.add(3,0,token);o.add(10,0,token);o.add(3,0,token)
    newer=o.add(1);o.add(3,0,tokens[0]);o.add(3,0,newer);o.add(2);o.add(6,0,newer,5)
    o.add(2);o.add(6,0,newer,INT_MAX);o.add(11,0,INT_MAX-1);o.add(2)
    o.add(11,0,INT_MAX);o.add(12);o.add(2);o.add(7,0,newer);o.add(11,0,0)
    cases.append(o)

    o=Oracle("maximum table, saturation and round robin")
    base=65536-5-3*256
    o.add(0,base,256)
    tokens=[o.add(1,base) for _ in range(256)]
    o.add(1,base)
    for token in tokens:
        assert o.add(2,base)==token
        o.add(4,base,token)
    for token in tokens:
        assert o.add(2,base)==token
        o.add(7,base,token)
    o.add(2,base)
    for token in tokens: o.add(10,base,token)
    for token in tokens[:32]: o.add(3,base,token);o.add(1,base)
    cases.append(o)

    o=Oracle("invalid input ranges and handles")
    for base in (INT_MIN,-1,65531,65536,INT_MAX):
        for cap in (INT_MIN,0,1,256,257,INT_MAX): o.add(0,base,cap)
        for code in range(1,13): o.add(code,base,INT_MAX,INT_MIN)
    for cap in (INT_MIN,-1,0,1,256,257,INT_MAX): o.add(13,0,cap)
    o.add(0,0,1);token=o.add(1)
    for invalid in (INT_MIN,-1,0,1,255,257,512,INT_MAX):
        for code in range(3,11):o.add(code,0,invalid,INT_MAX)
    o.add(2);o.add(6,0,token,INT_MIN);o.add(3,0,token)
    o.add(4,0,token);o.add(2);o.add(5,0,token);o.add(8,0,token)
    cases.append(o)

    for size in (1,2,8,32,128,256):
        for seed in range(4):
            rng=random.Random(size*100+seed)
            o=Oracle(("random",size,seed))
            bases=(0,4096)
            for base in bases: o.add(0,base,size)
            history={base:[] for base in bases}
            for _ in range(900):
                base=rng.choice(bases)
                table=o.tables[base]
                code=rng.randrange(1,13)
                if code==1:
                    handle=o.add(code,base)
                    if handle>0: history[base].append(handle)
                elif code==2:
                    o.add(code,base)
                elif code==11:
                    now=rng.choice([table.now, max(0,table.now-1),
                                    min(INT_MAX,table.now+rng.randrange(0,32)),INT_MAX])
                    o.add(code,base,now)
                elif code==12:
                    o.add(code,base)
                else:
                    pool=history[base]+[table.active,0,-1,INT_MIN,INT_MAX]
                    if table.active and code in (4,5,6,7,9) and rng.randrange(2):
                        token=table.active
                    else:
                        token=rng.choice(pool)
                    deadline=rng.choice([-1,table.now,min(INT_MAX,table.now+10),INT_MAX])
                    o.add(code,base,token,deadline)
            for base in bases:
                o.add(12,base)
                for token in history[base][-32:]:o.add(3,base,token)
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
            for i,(a,b) in enumerate(zip(got,want)):
                if a!=b:raise AssertionError((case.label,i,case.trace[i],a,b))
            raise AssertionError((case.label,result.returncode,result.stderr,len(got),len(want)))
        checked+=len(case.trace)
    if checked!=sum(len(case.trace) for case in cases):
        raise AssertionError("Incomplete cooperative oracle.")
    print(f"PASS: {checked} independent scheduler operations across {len(cases)} transcripts.")

if __name__=="__main__":
    main()
