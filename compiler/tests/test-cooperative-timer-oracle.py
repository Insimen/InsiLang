#!/usr/bin/env python3
"""Independent local logical-timer scheduling model; no host time or tasks."""
import random
import runpy
import struct
import sys
from pathlib import Path
sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command
Table=runpy.run_path(str(Path(__file__).with_name("test-cooperative-oracle.py")))["Table"]
MIN=-(2**63)
MAX=2**63-1
MAXGEN=MAX//256

class Timer:
    def __init__(self,scheduler,capacity):
        self.scheduler=scheduler
        self.rows=[(0,0,0,0,0) for _ in range(capacity)]
        self.now=0
        self.order=0

    def lookup(self,ticket):
        generation,index=divmod(ticket,256)
        if generation<1 or index>=len(self.rows):
            return None
        g,state,*_=self.rows[index]
        return index if g==generation and state else None

    def pending(self,table,task):
        index=table.lookup(task)
        return index is not None and 1<=table.rows[index][1]<=4

    def status(self,table,index):
        _,state,task,_,_=self.rows[index]
        return 4 if state==1 and not self.pending(table,task) else state

    def due(self,table,index):
        return self.status(table,index)==1 and self.rows[index][3]<=self.now

    def execute(self,table,code,a,b):
        if code==14:
            if b<0 or not self.pending(table,a) or any(r[1]==1 and r[2]==a for r in self.rows):
                return -1
            if self.order==MAX:return 0
            for i,(g,state,*_) in enumerate(self.rows):
                if state==0 and g<MAXGEN:
                    self.order+=1
                    self.rows[i]=(g+1,1,a,b,self.order)
                    return (g+1)*256+i
            return 0
        if code==15:return self.now
        if code==16:
            if a<self.now:return -1
            self.now=a;return 1
        if code==21:return sum(self.due(table,i) for i in range(len(self.rows)))
        if code==22:
            due=[i for i in range(len(self.rows)) if self.due(table,i)]
            if not due:return 0
            index=min(due,key=lambda i:self.rows[i][3:5])
            g,_,task,deadline,order=self.rows[index]
            self.rows[index]=(g,2,task,deadline,order)
            return g*256+index
        index=self.lookup(a)
        if index is None:return -1
        g,_,task,deadline,order=self.rows[index]
        state=self.status(table,index)
        if code==17:return state
        if code==18:return task
        if code==19:return deadline
        if code==20:return int(self.due(table,index))
        if code==23:
            if state!=1:return -1
            self.rows[index]=(g,3,task,deadline,order);return 1
        if code==24:
            if state<2:return -1
            self.rows[index]=(g,0,0,0,0);return 1
        raise AssertionError("unknown command")

class Oracle:
    def __init__(self,label):
        self.label=label
        self.tables={}
        self.timers={}
        self.trace=[]
        self.results=[]

    def execute(self,code,base,a,b):
        if code==0:
            if not 1<=a<=256 or not 0<=base<=65536-5-3*a or base in self.tables:return -1
            self.tables[base]=Table(a);return 1
        if code<12:return self.tables[base].execute(code,a,b) if base in self.tables else -1
        if code==13:return 5+5*a if 1<=a<=256 else -1
        if code==12:
            if a not in self.tables or not 1<=b<=256 or not 0<=base<=65536-5-5*b or base in self.timers:return -1
            if not (base+5+5*b<=a or a+5+3*len(self.tables[a].rows)<=base):return -1
            self.timers[base]=Timer(a,b);return 1
        if base not in self.timers:return -1
        timer=self.timers[base]
        return timer.execute(self.tables[timer.scheduler],code,a,b)

    def add(self,code,base=0,a=0,b=0):
        self.trace.append((code,base,a,b))
        result=self.execute(code,base,a,b)
        self.results.append(result);return result

    def data(self):return b"".join(struct.pack(">Bqqq",*item) for item in self.trace)
    def expected(self):return "".join(f"{v}\n" for v in self.results).encode()

def corpus():
    cases=[]
    o=Oracle("ordered delivery, tie order after row reuse, stale/cancel")
    sched,timer=0,100
    o.add(0,sched,4);o.add(12,timer,sched,4)
    tasks=[o.add(1,sched) for _ in range(4)]
    t0=o.add(14,timer,tasks[0],5)
    t1=o.add(14,timer,tasks[1],3)
    t2=o.add(14,timer,tasks[2],5)
    t3=o.add(14,timer,tasks[3],5)
    o.add(14,timer,tasks[0],0);o.add(21,timer);o.add(22,timer)
    o.add(16,timer,3);o.add(22,timer);o.add(24,timer,t1)
    replacement=o.add(14,timer,tasks[1],5)
    o.add(16,timer,5);o.add(21,timer)
    for expected in (t0,t2,t3,replacement):
        assert o.add(22,timer)==expected
        o.add(17,timer,expected);o.add(18,timer,expected);o.add(19,timer,expected);o.add(24,timer,expected)
    for task in tasks:o.add(3,sched,task)
    # Explicit caller wake; timer polling did not alter the blocked task.
    active=o.add(2,sched);o.add(5,sched,active)
    blocked=o.add(14,timer,active,10);o.add(16,timer,10);o.add(22,timer)
    o.add(3,sched,active);o.add(8,sched,active);o.add(24,timer,blocked)
    stale=o.add(14,timer,tasks[1],15);o.add(9,sched,tasks[1])
    o.add(17,timer,stale);o.add(16,timer,15);o.add(22,timer)
    o.add(10,sched,tasks[1]);new=o.add(1,sched)
    o.add(17,timer,stale);o.add(14,timer,new,15);o.add(22,timer);o.add(24,timer,stale)
    cancel=o.add(14,timer,tasks[2],MAX);o.add(23,timer,cancel);o.add(16,timer,MAX);o.add(17,timer,cancel);o.add(24,timer,cancel)
    o.add(16,timer,0);o.add(15,timer);o.add(3,sched,tasks[2])
    cases.append(o)

    o=Oracle("capacity, invalid regions and signed extrema")
    for cap in (MIN,-1,0,1,256,257,MAX):o.add(13,0,cap)
    for base in (MIN,-1,65532,65536,MAX):
        o.add(12,base,0,1)
        for code in range(14,25):o.add(code,base,MAX,MIN)
    o.add(0,0,256)
    for base in (0,1,772,64252,65535,MAX):o.add(12,base,0,256)
    for cap in (MIN,0,257,MAX):o.add(12,1000,0,cap)
    o.add(12,64251,0,256);o.add(12,64251,0,256)
    task=o.add(1,0)
    for invalid in (MIN,-1,0,1,255,257,MAX):o.add(14,64251,invalid,0)
    o.add(14,64251,task,MIN)
    ticket=o.add(14,64251,task,0)
    for invalid in (MIN,-1,0,1,255,257,MAX):
        for code in (17,18,19,20,23,24):o.add(code,64251,invalid)
    o.add(24,64251,ticket);o.add(21,64251);o.add(22,64251);o.add(24,64251,ticket)
    cases.append(o)

    for size in (1,2,8,32,128,256):
        for seed in range(4):
            rng=random.Random(size*1000+seed)
            o=Oracle(("random",size,seed))
            configs=((0,1024),(4096,5120))
            tasks={s:[] for s,t in configs}; tickets={t:[] for s,t in configs}
            for sched,timer in configs:o.add(0,sched,size);o.add(12,timer,sched,size)
            for _ in range(850):
                sched,timer=rng.choice(configs)
                table=o.tables[sched]; clock=o.timers[timer]
                code=rng.choice(list(range(1,12))+[14,14,15,16,17,18,19,20,21,22,23,24])
                if code==1:
                    t=o.add(1,sched)
                    if t>0:tasks[sched].append(t)
                elif code==2:o.add(2,sched)
                elif code==11:o.add(11,sched,rng.choice([table.now,max(0,table.now-1),min(MAX,table.now+10),MAX]))
                elif code<12:
                    pool=tasks[sched]+[table.active,0,-1,MIN,MAX]
                    t=table.active if table.active and code in (4,5,6,7,9) and rng.randrange(2) else rng.choice(pool)
                    o.add(code,sched,t,rng.choice([-1,table.now,min(MAX,table.now+10),MAX]))
                elif code==14:
                    t=rng.choice(tasks[sched]+[0,-1,MIN,MAX])
                    handle=o.add(code,timer,t,rng.choice([-1,clock.now,min(MAX,clock.now+10),MAX]))
                    if handle>0:tickets[timer].append(handle)
                elif code==16:o.add(code,timer,rng.choice([MIN,max(0,clock.now-1),clock.now,min(MAX,clock.now+10),MAX]))
                elif code in (15,21,22):o.add(code,timer)
                else:o.add(code,timer,rng.choice(tickets[timer]+[0,-1,MIN,MAX]))
            for sched,timer in configs:
                o.add(21,timer)
                for handle in tickets[timer][-32:]:o.add(17,timer,handle);o.add(20,timer,handle)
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
    if checked!=sum(len(case.trace) for case in cases):raise AssertionError("Incomplete timer oracle.")
    print(f"PASS: {checked} independent scheduler/timer operations across {len(cases)} transcripts.")

if __name__=="__main__":main()
