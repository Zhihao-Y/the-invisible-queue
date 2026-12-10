"""Hypothetical paired residual perturbations; no Phase 4 refitting."""
from pathlib import Path
import argparse
import numpy as np
import pandas as pd
import statsmodels.api as sm
from phase5_models import make_design
from phase5_derived import profile
from scipy.special import expit


def main():
    p=argparse.ArgumentParser();p.add_argument('--input',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True);p.add_argument('--reps',type=int,default=50)
    p.add_argument('--fit-reps',type=int,default=8)
    a=p.parse_args();d=pd.read_parquet(a.input)
    ids,ix=np.unique(d.courier_id.to_numpy(),return_inverse=True)
    pool=d[['g1_actual_residual_min','g2_actual_residual_min']].dropna().to_numpy(float)
    rng=np.random.default_rng(20261210)
    g1a=d.g1_A_min.to_numpy();g1b=d.g1_B_min.to_numpy();g2=d.g2_AB_min.to_numpy()
    sA=(d.eta_A.to_numpy()-d.decision_time.to_numpy())/60
    sB=(d.eta_B.to_numpy()-d.decision_time.to_numpy())/60
    y=d.choice_AB.to_numpy();dd=d.delta_D_m.to_numpy()
    def evaluate(e1,e2):
        a1=np.maximum(0,g1a+e1);b1=np.maximum(0,g1b+e1);second=np.maximum(0,g2+e2)
        devAab=a1-sA;devBab=a1+second-sB
        devBba=b1-sB;devAba=b1+second-sA
        lab=np.maximum(0,devAab)+np.maximum(0,devBab)
        lba=np.maximum(0,devBba)+np.maximum(0,devAba)
        nab=(devAab>0).astype(int)+(devBab>0).astype(int)
        nba=(devBba>0).astype(int)+(devAba>0).astype(int)
        dl=lba-lab;dn=nba-nab
        cdl=dd*dl<0;cln=dl*dn<0
        choose=(y==1)==(dl>0)
        return cdl,cln,choose,dl,dn
    base_dl,base_ln,base_choose,_,_=evaluate(0,0)
    assert np.array_equal(base_dl,d.conflict_D_L.to_numpy())
    assert np.array_equal(base_ln,d.conflict_L_N.to_numpy())
    assert abs(base_choose[base_dl].mean()-d.loc[base_dl,'choose_commitment'].mean())<1e-12
    rows=[]
    for r in range(a.reps):
        sampled=pool[rng.integers(0,len(pool),size=len(ids))]
        dl,ln,chosen,new_l,new_n=evaluate(sampled[ix,0],sampled[ix,1])
        row=dict(replicate=r+1,n_DL=int(dl.sum()),n_LN=int(ln.sum()),
            DL_jaccard=int((dl&base_dl).sum())/int((dl|base_dl).sum()),
            LN_jaccard=int((ln&base_ln).sum())/int((ln|base_ln).sum()),
            DL_retention=int((dl&base_dl).sum())/int(base_dl.sum()),
            LN_retention=int((ln&base_ln).sum())/int(base_ln.sum()),
            choose_commitment=float(chosen[dl].mean()),
            choose_min_total=float(chosen[ln].mean()))
        if r<a.fit_reps:
            d2=d.copy();d2['delta_L_min']=new_l;d2['delta_N']=new_n
            X=make_design(d2,3);fit=sm.GLM(y,X,family=sm.families.Binomial()).fit(maxiter=75,disp=0)
            cols=list(X.columns);beta=fit.params.to_numpy()
            def pred(state,fs):
                q=profile([225],[2.3],[state],[fs],[7])
                return float(expit(make_design(q,3)[cols].to_numpy()[0]@beta))
            row['deadline_probability_difference']=pred(-8.7,1)-pred(-15.325,1)
            row['fcfs_probability_difference']=pred(-11.867,1)-pred(-11.867,-1)
        rows.append(row)
    res=pd.DataFrame(rows);res.to_csv(a.out/'prediction_error_sensitivity.csv',index=False)
    print(res.agg(['mean','min','max']).T.to_string())

if __name__=='__main__':main()
