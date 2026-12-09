#!/usr/bin/env python3
# List the quant type of every tensor in a GGUF, grouped by tensor name. Usage: gguf_tensor_types.py FILE.gguf
import struct,sys,collections
T={0:'F32',1:'F16',2:'Q4_0',3:'Q4_1',6:'Q5_0',7:'Q5_1',8:'Q8_0',9:'Q8_1',10:'Q2_K',11:'Q3_K',12:'Q4_K',13:'Q5_K',14:'Q6_K',15:'Q8_K',16:'IQ2_XXS',17:'IQ2_XS',18:'IQ3_XXS',19:'IQ1_S',20:'IQ4_NL',21:'IQ3_S',22:'IQ2_S',23:'IQ4_XS',24:'I8',25:'I16',26:'I32',27:'I64',28:'F64',29:'IQ1_M',30:'BF16'}
f=open(sys.argv[1],'rb')
def u(fmt):return struct.unpack('<'+fmt,f.read(struct.calcsize(fmt)))[0]
def s():return f.read(u('Q')).decode('utf-8','replace')
sz={0:1,1:1,2:2,3:2,4:4,5:4,6:4,7:1,10:8,11:8,12:8}
def val(t):
  if t==8:return s()
  if t==9:
    et=u('I');n=u('Q');return [val(et) for _ in range(n)]
  return f.read(sz[t])
f.read(4);u('I');n=u('Q');kv=u('Q')
meta={}
for _ in range(kv):
  k=s();t=u('I');v=val(t)
  if k in('general.architecture','general.file_type'):meta[k]=v
print(meta)
c=collections.Counter();ex={}
for _ in range(n):
  name=s();nd=u('I');[u('Q') for _ in range(nd)];t=u('I');u('Q')
  key=(T.get(t,t),name.split('.',2)[-1] if name.startswith('blk.') else name)
  c[key]+=1
for (t,nm),k in sorted(c.items()):print(f'{t:8} {k:4} {nm}')
