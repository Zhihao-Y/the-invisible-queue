"""Numeric source data, supported competition boundaries and lightweight diagnostics.

No graphics are generated here. This script reuses cached full-model estimates.
"""
from pathlib import Path
import argparse
import numpy as np
import pandas as pd
from scipy.special import expit
from scipy.spatial import cKDTree
from phase5_models import make_design, p_ci, clustered_rate


def fit_cache(root, name):
    z=np.load(root/"models"/f"{name}_clustered.npz")
    return z["beta"],z["cov"],list(z["columns"])


def profile(x,y,state,fcfs,wait_abs,n_adv=0):
    return pd.DataFrame({"delta_D_m":-np.asarray(x),"delta_L_min":np.asarray(y),
      "delta_F_final":np.asarray(fcfs),"delta_W_min":np.asarray(wait_abs)*np.asarray(fcfs),
      "earliest_deadline_state_min":np.asarray(state),"delta_N":np.asarray(n_adv)})


def predict(model, cache, frame):
    beta,cov,cols=cache
    X=make_design(frame,model)[cols].to_numpy()
    return expit(np.clip(X@beta,-35,35))


def support_count(data,x,y,scale_x=200,scale_y=1.0):
    tree=cKDTree(np.c_[data.additional_distance_m.to_numpy()/scale_x,
                       data.tardiness_avoided_min.to_numpy()/scale_y])
    return tree.query_ball_point(np.c_[np.asarray(x)/scale_x,np.asarray(y)/scale_y],
                                 r=1.0,return_length=True)


def boundary(grid, probability, support, label, cache, model, state,fcfs,wait):
    rows=[]
    beta,cov,cols=cache
    for x,z in grid.assign(prob=probability,supported=support).groupby("additional_distance_m"):
        z=z.sort_values("tardiness_avoided_min")
        yy=z.tardiness_avoided_min.to_numpy()
        pp=z.prob.to_numpy()
        ok=z.supported.to_numpy()
        crosses=np.flatnonzero(((pp[:-1]-.5)*(pp[1:]-.5)<=0) & ok[:-1] & ok[1:])
        if len(crosses)!=1:
            continue
        j=crosses[0]
        if pp[j+1]==pp[j]:
            continue
        y0=yy[j]+(.5-pp[j])*(yy[j+1]-yy[j])/(pp[j+1]-pp[j])
        X=make_design(profile([x],[y0],[state],[fcfs],[wait]),model)[cols].to_numpy()[0]
        se_eta=np.sqrt(max(0,X@cov@X))
        h=.05
        xp=make_design(profile([x],[y0+h],[state],[fcfs],[wait]),model)[cols].to_numpy()[0]
        xm=make_design(profile([x],[y0-h],[state],[fcfs],[wait]),model)[cols].to_numpy()[0]
        slope=((xp-xm)@beta)/(2*h)
        se_y=se_eta/abs(slope) if abs(slope)>1e-6 else np.nan
        rows.append(dict(curve=label,additional_distance_m=x,tardiness_avoided_min=y0,
            ci_low=max(0,y0-1.96*se_y),ci_high=min(8,y0+1.96*se_y),
            se_boundary=se_y,gradient=slope))
    return pd.DataFrame(rows)


def difference_ci(a,b,cov):
    p1,_,_,g1=a;p0,_,_,g0=b
    se=np.sqrt(max(0,(g1-g0)@cov@(g1-g0)))
    return dict(p1=p1,p0=p0,difference=p1-p0,ci_low=p1-p0-1.96*se,
                ci_high=p1-p0+1.96*se)


def main():
    ap=argparse.ArgumentParser();ap.add_argument("--input",type=Path,required=True)
    ap.add_argument("--out",type=Path,required=True);a=ap.parse_args()
    out=a.out;src=out/"source_data"
    d=pd.read_parquet(a.input)
    dl=d[d.conflict_D_L].copy()
    ln=d[d.conflict_L_N].copy()
    cache={m:fit_cache(out,f"M{m}") for m in range(1,5)}
    context_distant=float(dl.earliest_deadline_state_min.quantile(.25))
    context_near=float(dl.earliest_deadline_state_min.quantile(.75))
    context_median=float(dl.earliest_deadline_state_min.median())
    wait=7.0 # common observed support for both FCFS directions
    gx=np.arange(0,1200.1,25);gy=np.arange(0,8.001,.1)
    xx,yy=np.meshgrid(gx,gy,indexing="ij")
    g=pd.DataFrame({"additional_distance_m":xx.ravel(),"tardiness_avoided_min":yy.ravel()})
    n_all=support_count(dl,g.additional_distance_m,g.tardiness_avoided_min)
    plus=dl[dl.FCFS_supports_commitment==1]
    minus=dl[dl.FCFS_supports_commitment==-1]
    n_plus=support_count(plus,g.additional_distance_m,g.tardiness_avoided_min)
    n_minus=support_count(minus,g.additional_distance_m,g.tardiness_avoided_min)
    far=dl[(dl.earliest_deadline_state_min-context_distant).abs()<=3]
    near=dl[(dl.earliest_deadline_state_min-context_near).abs()<=3]
    n_far=support_count(far,g.additional_distance_m,g.tardiness_avoided_min)
    n_near=support_count(near,g.additional_distance_m,g.tardiness_avoided_min)
    g["n_local_all"]=n_all;g["n_local_fcfs_commitment"]=n_plus
    g["n_local_fcfs_efficiency"]=n_minus
    g["n_local_deadline_distant"]=n_far;g["n_local_deadline_near"]=n_near
    common=(n_all>=15)&(n_far>=5)&(n_near>=5)
    fcfs_common=(n_plus>=8)&(n_minus>=5)
    g["support_a"]=n_plus>=15
    g["support_b"]=common
    g["support_c"]=fcfs_common
    for model,label,state,fcfs in [
      (1,"p_M1",context_median,1),(2,"p_M2",context_median,1),
      (3,"p_M3_distant",context_distant,1),(3,"p_M3_near",context_near,1),
      (3,"p_M3_fcfs_commitment",context_median,1),
      (3,"p_M3_fcfs_efficiency",context_median,-1)]:
        frame=profile(g.additional_distance_m.to_numpy(),g.tardiness_avoided_min.to_numpy(),
                      np.full(len(g),state),np.full(len(g),fcfs),np.full(len(g),wait))
        g[label]=predict(model,cache[model],frame)
    g["class_b"]=np.where(~common,"Unsupported",np.where(
        (g.p_M3_distant>=.5)&(g.p_M3_near>=.5),"Commitment in both",
        np.where((g.p_M3_distant<.5)&(g.p_M3_near<.5),"Efficiency in both","Reversal")))
    g["class_c"]=np.where(~fcfs_common,"Unsupported",np.where(
        (g.p_M3_fcfs_commitment>=.5)&(g.p_M3_fcfs_efficiency>=.5),"Commitment in both",
        np.where((g.p_M3_fcfs_commitment<.5)&(g.p_M3_fcfs_efficiency<.5),"Efficiency in both","FCFS changes predicted winner")))
    g.to_csv(src/"figure03_competition_grid.csv",index=False)
    boundaries=[]
    for label,model,col,support,state,fcfs in [
      ("M1 fixed",1,"p_M1",g.support_a.to_numpy(),context_median,1),
      ("M2 nonlinear",2,"p_M2",g.support_a.to_numpy(),context_median,1),
      (f"Deadline {context_distant:.1f} min",3,"p_M3_distant",common,context_distant,1),
      (f"Deadline {context_near:.1f} min",3,"p_M3_near",common,context_near,1),
      ("FCFS supports commitment",3,"p_M3_fcfs_commitment",fcfs_common,context_median,1),
      ("FCFS supports efficiency",3,"p_M3_fcfs_efficiency",fcfs_common,context_median,-1)]:
        z=boundary(g,g[col].to_numpy(),support,label,cache[model],model,state,fcfs,wait)
        if not z.empty:boundaries.append(z)
    bd=pd.concat(boundaries,ignore_index=True) if boundaries else pd.DataFrame(columns=["curve","additional_distance_m","tardiness_avoided_min","ci_low","ci_high"])
    bd.to_csv(src/"figure03_boundaries.csv",index=False)

    x,y=225,2.3
    rep=[]
    for model,label,state,fs in [(1,"M1",context_median,1),(2,"M2",context_median,1),
      (3,"M3 distant",context_distant,1),(3,"M3 near",context_near,1),
      (3,"M3 FCFS commitment",context_median,1),(3,"M3 FCFS efficiency",context_median,-1)]:
        beta,V,cols=cache[model]
        X=make_design(profile([x],[y],[state],[fs],[wait]),model)[cols].to_numpy()
        pr,lo,hi,gr=p_ci(beta,V,X)
        rep.append(dict(model=label,additional_distance_m=x,tardiness_avoided_min=y,
                        deadline_state_min=state,fcfs_support=fs,wait_abs_min=wait,
                        probability=pr,ci_low=lo,ci_high=hi))
    pd.DataFrame(rep).to_csv(src/"representative_probabilities.csv",index=False)
    beta,V,cols=cache[3]
    def pc(state,fs):
        X=make_design(profile([x],[y],[state],[fs],[wait]),3)[cols].to_numpy()
        return p_ci(beta,V,X)
    contrasts=pd.DataFrame([dict(comparison="near minus distant",**difference_ci(pc(context_near,1),pc(context_distant,1),V)),
      dict(comparison="FCFS commitment minus efficiency",**difference_ci(pc(context_median,1),pc(context_median,-1),V))])
    contrasts.to_csv(out/"representative_probability_contrasts.csv",index=False)

    # M4 average predicted probability of choosing minimum total lateness among
    # actually observed L-N conflicts, oriented to the minimum-total option.
    beta,V,cols=cache[4]
    X=make_design(ln,4)[cols].to_numpy()
    orient=np.sign(ln.delta_L_min.to_numpy())
    oriented=X*orient[:,None]
    adjusted=p_ci(beta,V,oriented)
    raw=clustered_rate(ln,"choose_min_total_lateness","courier_id")
    neutral=ln.copy()
    neutral[["delta_D_m","delta_F_final","delta_W_min"]]=0
    X0=make_design(neutral,4)[cols].to_numpy()*orient[:,None]
    neutral_result=p_ci(beta,V,X0)
    goal=pd.DataFrame([dict(type="Raw observed",probability=raw["proportion"],ci_low=raw["ci_low"],ci_high=raw["ci_high"],n=len(ln)),
                       dict(type="M4 fitted, observed profiles",probability=adjusted[0],ci_low=adjusted[1],ci_high=adjusted[2],n=len(ln)),
                       dict(type="M4 standardized, D/F/W zero",probability=neutral_result[0],ci_low=neutral_result[1],ci_high=neutral_result[2],n=len(ln))])
    goal.to_csv(src/"figure03d_goal_conflict.csv",index=False)
    ln["distance_advantage_total_m"]=ln.delta_D_m*np.sign(ln.delta_L_min)
    ln["FCFS_supports_total"]=ln.delta_F_final*np.sign(ln.delta_L_min)
    ln[["distance_advantage_total_m","FCFS_supports_total","delta_L_min","delta_N"]].describe(percentiles=[.05,.25,.5,.75,.95]).to_csv(out/"goal_conflict_covariates.csv")

    # Earlier-deadline priority by point-predicted first-stop attainability;
    # exploratory descriptive check only, no post-decision outcome as predictor.
    de=d[(d.delta_D_m.abs()>1e-6)&(d.eta_A!=d.eta_B)].copy()
    early_A=de.eta_A<de.eta_B
    de["early_attainable"]=np.where(early_A,de.attainable_A,de.attainable_B)
    de["early_delivered_first"]=np.where(early_A,de.choice_AB,1-de.choice_AB)
    de["near_A"]=de.delta_D_m>0
    de=de[de.near_A!=early_A]
    e=[]
    for val,z in de.groupby("early_attainable"):
        e.append(dict(attainable=val,**clustered_rate(z,"early_delivered_first","courier_id")))
    pd.DataFrame(e).to_csv(out/"goal_attainability_exploratory.csv",index=False)
    details=pd.DataFrame([dict(metric="D-L conflict n",value=len(dl)),
       dict(metric="L-N conflict n",value=len(ln)),
       dict(metric="deadline distant min",value=context_distant),
       dict(metric="deadline near min",value=context_near),
       dict(metric="deadline context windows n distant",value=len(far)),
       dict(metric="deadline context windows n near",value=len(near)),
       dict(metric="common support cells b",value=int(common.sum())),
       dict(metric="common support cells c",value=int(fcfs_common.sum())),
       dict(metric="reversal supported cells b",value=int((g.class_b=="Reversal").sum())),
       dict(metric="FCFS changes supported cells c",value=int((g.class_c=="FCFS changes predicted winner").sum()))])
    grid_tree=cKDTree(g[["additional_distance_m","tardiness_avoided_min"]].to_numpy()/[25,.1])
    _,episode_grid=grid_tree.query(dl[["additional_distance_m","tardiness_avoided_min"]].to_numpy()/[25,.1])
    mapped=g.iloc[episode_grid]
    details=pd.concat([details,pd.DataFrame([
       dict(metric="D-L episodes mapped to reversal b",value=int((mapped.class_b=="Reversal").sum())),
       dict(metric="D-L episodes mapped to FCFS winner change c",value=int((mapped.class_c=="FCFS changes predicted winner").sum())),
       dict(metric="D-L episodes mapped to supported cells b",value=int(mapped.support_b.sum())),
       dict(metric="D-L episodes mapped to supported cells c",value=int(mapped.support_c.sum()))])],ignore_index=True)
    details.to_csv(out/"competition_support_summary.csv",index=False)
    print(details.to_string(index=False))
    print(bd.groupby("curve").size().to_string() if not bd.empty else "No supported 50% boundaries")
    print(contrasts.to_string(index=False))
    print(goal.to_string(index=False))

if __name__=="__main__":main()
