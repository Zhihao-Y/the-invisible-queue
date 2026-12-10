"""Pack cached Phase 5 estimates, source tables and compact results workbook."""
from pathlib import Path
import argparse
import numpy as np
import pandas as pd
from phase5_derived import fit_cache,profile
from phase5_models import make_design,p_ci

def main():
    p=argparse.ArgumentParser();p.add_argument('--out',type=Path,required=True);a=p.parse_args();o=a.out
    fit=pd.read_csv(o/'model_fit.csv');coef=pd.read_csv(o/'model_coefficients_full.csv')
    wald=pd.read_csv(o/'model_wald_tests.csv');rep=pd.read_csv(o/'source_data/representative_probabilities.csv')
    contrasts=pd.read_csv(o/'representative_probability_contrasts.csv')
    base=pd.read_csv(o/'table01_joint_choice_models.csv')
    base=base[base.panel!='A. Interpretable contrasts'].copy()
    # Fixed-weight statistical substitution, with a rider-clustered delta-method CI.
    beta,V,cols=fit_cache(o,'M1');i=cols.index('D_100m');j=cols.index('L_1min')
    ratio=100*beta[j]/beta[i]
    grad=np.zeros(len(beta));grad[i]=-100*beta[j]/beta[i]**2;grad[j]=100/beta[i]
    se=np.sqrt(grad@V@grad)
    rows=[]
    for m in ['M1','M2','M3','M4']:
        _,_,cols=fit_cache(o,m)
        model=int(m[1]);frame=profile([225],[2.3],[-11.867],[1],[7],[0])
        b,V,_=fit_cache(o,m);X=make_design(frame,model)[cols].to_numpy()
        val,lo,hi,_=p_ci(b,V,X)
        rows.append(dict(panel='A. Interpretable contrasts',measure='P choose commitment at 225m / 2.3min / FCFS + / age 7min / deadline -11.9min / delta_N 0',model=m,value=val,ci_low=lo,ci_high=hi,p_value=np.nan))
    rows.append(dict(panel='A. Interpretable contrasts',measure='M1 equivalent additional distance per 1 min total lateness avoided (m)',model='M1',value=ratio,ci_low=ratio-1.96*se,ci_high=ratio+1.96*se,p_value=np.nan))
    table=pd.concat([base,pd.DataFrame(rows)],ignore_index=True)
    order={'A. Interpretable fixed estimates':0,'A. Interpretable contrasts':1,'B. Specification and fit':2,'C. Joint tests':3}
    table['sort']=table.panel.map(order);table=table.sort_values(['sort','measure','model']).drop(columns='sort')
    table.to_csv(o/'table01_joint_choice_models.csv',index=False)
    md=['# Table 1 | Joint choice models','',
        'All models use 73,867 two-order episodes and 4,620 couriers. Positive advantage values favour A-first. Rider-clustered 95% CIs; no intercept.','',
        '| Measure | M1 | M2 | M3 | M4 |','|---|---:|---:|---:|---:|']
    lookup={}
    for _,r in table.iterrows():
        if r.panel.startswith('C.'):continue
        value=r.value
        if pd.isna(value):continue
        if r.measure in ['n','riders','df']:s=f'{value:,.0f}'
        elif r.measure in ['log_likelihood','AIC','BIC']:s=f'{value:,.1f}'
        elif r.measure.startswith('P choose'):s=f'{value*100:.1f}% [{r.ci_low*100:.1f}, {r.ci_high*100:.1f}]'
        elif r.measure.startswith('M1 equivalent'):s=f'{value:.1f} [{r.ci_low:.1f}, {r.ci_high:.1f}]'
        elif r.panel.startswith('A.') and pd.notna(r.ci_low):s=f'{value:.3f} [{r.ci_low:.3f}, {r.ci_high:.3f}]'
        else:s=f'{value:.4f}'
        lookup[(r.measure,r.model)]=s
    labels=[('D_100m','Distance advantage, +100 m (logit coefficient)'),('L_1min','Total lateness advantage, +1 min (logit coefficient)'),('FCFS','Earlier order identity (logit coefficient)'),('W_10min','Waiting gap, +10 min (logit coefficient)'),
      ('M1 equivalent additional distance per 1 min total lateness avoided (m)','Equivalent additional distance per 1 min, M1 (m)'),
      ('P choose commitment at 225m / 2.3min / FCFS + / age 7min / deadline -11.9min / delta_N 0','Representative commitment probability'),
      ('n','Episodes'),('riders','Couriers'),('df','Parameters'),('log_likelihood','Log likelihood'),('AIC','AIC'),('BIC','BIC'),('cv_log_loss','Courier-fold log loss'),('cv_brier','Courier-fold Brier')]
    for key,label in labels:
        md.append('| '+label+' | '+' | '.join(lookup.get((key,m),'—') for m in ['M1','M2','M3','M4'])+' |')
    md+=['','*M2 adds odd spline hinges. M3 adds continuous deadline interactions. M4 adds the expected late-order count advantage. Full basis coefficients and clustered SEs are in `model_coefficients_full.csv`. The representative row fixes distance cost at 225 m, lateness avoided at 2.3 min, FCFS in favour of commitment with a 7 min order-age gap, earlier deadline state at −11.9 min, and delta_N at 0.*']
    (o/'table01_joint_choice_models.md').write_text('\n'.join(md)+'\n')
    sheets={'Models':fit,'Table1':table,'Wald tests':wald,'Contrasts':contrasts,
      'Conflict rates':pd.read_csv(o/'conflict_raw_rates.csv'),
      'Support':pd.read_csv(o/'competition_support_summary.csv'),
      'Goals':pd.read_csv(o/'source_data/figure03d_goal_conflict.csv'),
      'Sensitivity':pd.read_csv(o/'prediction_error_sensitivity.csv').agg(['mean','min','max']).T.reset_index().rename(columns={'index':'measure'}),
      'Exploratory':pd.read_csv(o/'goal_attainability_exploratory.csv'),
      'Correlations':pd.read_csv(o/'predictor_correlations.csv')}
    with pd.ExcelWriter(o/'phase5_summary.xlsx',engine='openpyxl') as writer:
        for name,df in sheets.items():
            df.to_excel(writer,sheet_name=name,index=False)
            ws=writer.sheets[name];ws.freeze_panes='A2';ws.auto_filter.ref=ws.dimensions
            from openpyxl.styles import Font,PatternFill
            for c in ws[1]:c.font=Font(bold=True,color='34443D');c.fill=PatternFill('solid',fgColor='F9E9AE')
            for col in ws.columns:
                width=min(52,max(11,max(len(str(c.value or '')) for c in col[:100])+2))
                ws.column_dimensions[col[0].column_letter].width=width
    print('M1 distance substitute m/min',ratio,'CI',ratio-1.96*se,ratio+1.96*se)

if __name__=='__main__':main()
