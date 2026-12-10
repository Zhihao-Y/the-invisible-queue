options(stringsAsFactors=FALSE)
suppressPackageStartupMessages({library(data.table); library(sandwich)})
set.seed(4000)
root <- getwd()
out <- file.path(root,"outputs/phase3_revision")
for(d in c("tables","source_data","figures","diagnostics")) dir.create(file.path(out,d),recursive=TRUE,showWarnings=FALSE)
save_csv <- function(x,name,sub="tables") fwrite(x,file.path(out,sub,paste0(name,".csv")))
p <- fread("data/processed/two_order_episodes.csv.gz")
stopifnot(nrow(p)==73867L,all(p$order_A<p$order_B),all(p$Y_first_A%in%0:1))
N <- nrow(p)
cluster_rate <- function(ids,y) {
  z <- data.table(id=ids,y=as.numeric(y))
  q <- mean(z$y); g <- uniqueN(z$id); n <- nrow(z)
  s <- z[,.(r=sum(y-q)),by=id]$r
  se <- sqrt(g/(g-1)*sum(s^2)/n^2)
  c(rate=q,se=se,lo=max(0,q-1.96*se),hi=min(1,q+1.96*se),clusters=g)
}
rate_row <- function(z,y) as.list(cluster_rate(z$courier_id,y))
p[, near_A:=fifelse(abs(delta_D_km)<1e-9,NA_integer_,as.integer(delta_D_km>0))]
p[, eta_A_first:=fifelse(eta_A==eta_B,NA_integer_,as.integer(eta_A<eta_B))]
p[, order_A_first:=fifelse(delta_F==0,NA_integer_,as.integer(delta_F>0))]
rule_defs <- list("Nearest first"="near_A","Earlier ETA first"="eta_A_first","Earlier order first"="order_A_first")
rules <- rbindlist(lapply(names(rule_defs),function(nm){z<-p[!is.na(get(rule_defs[[nm]]))];r<-rate_row(z,z$Y_first_A==z[[rule_defs[[nm]]]]);cbind(data.table(rule=nm,n=nrow(z),follow=sum(z$Y_first_A==z[[rule_defs[[nm]]]]),against=nrow(z)-sum(z$Y_first_A==z[[rule_defs[[nm]]]]),ties=N-nrow(z),tie_share=(N-nrow(z))/N),as.data.table(r))}))
save_csv(rules,"rules")
pair_defs <- list(c("Nearest first","Earlier ETA first"),c("Nearest first","Earlier order first"),c("Earlier ETA first","Earlier order first"))
conf <- rbindlist(lapply(pair_defs,function(pair){a<-rule_defs[[pair[1]]];b<-rule_defs[[pair[2]]];eligible<-p[!is.na(get(a)) & !is.na(get(b))];z<-eligible[get(a)!=get(b)];r<-rate_row(z,z$Y_first_A==z[[a]]);cbind(data.table(rule_1=pair[1],rule_2=pair[2],eligible=nrow(eligible),n=nrow(z),conflict_rate=nrow(z)/nrow(eligible),choose_1=sum(z$Y_first_A==z[[a]]),choose_2=sum(z$Y_first_A==z[[b]])),as.data.table(r))}))
save_csv(conf,"rule_conflicts")

p[,`:=`(distance_100m=delta_D_km*10,eta_gap_5min=delta_slack_min/5,
        wait_diff_5min=(wait_A_min-wait_B_min)/5,
        hinge10=(pmax(0,10-slack_A_min)-pmax(0,10-slack_B_min))/5,
        hinge0=(pmax(0,-slack_A_min)-pmax(0,-slack_B_min))/5,
        overdue_diff=as.integer(slack_A_min<0)-as.integer(slack_B_min<0))]
fit <- function(f) suppressWarnings(glm(f,data=p,family=binomial()))
m1 <- fit(Y_first_A ~ 0+distance_100m+eta_gap_5min+delta_F)
mw <- fit(Y_first_A ~ 0+distance_100m+eta_gap_5min+delta_F+wait_diff_5min)
md <- fit(Y_first_A ~ 0+distance_100m+eta_gap_5min+delta_F+wait_diff_5min+hinge10+hinge0+overdue_diff)
md_smooth <- fit(Y_first_A ~ 0+distance_100m+eta_gap_5min+delta_F+wait_diff_5min+hinge10+hinge0)
mods <- list(M1=m1,waiting=mw,deadline=md,deadline_no_step=md_smooth)
vc <- lapply(mods,function(m)vcovCL(m,cluster=p$courier_id,type="HC1"))
model_rows <- rbindlist(lapply(names(mods),function(nm){m<-mods[[nm]];se<-sqrt(diag(vc[[nm]]));b<-coef(m);data.table(model=nm,term=names(b),beta=unname(b),se_cluster=unname(se),ci_low=unname(b-1.96*se),ci_high=unname(b+1.96*se),p_value=unname(2*pnorm(-abs(b/se))),odds_ratio=unname(exp(b)),n=nobs(m),couriers=uniqueN(p$courier_id),AIC=AIC(m))}))
save_csv(model_rows,"model_results")
diagnostics <- rbindlist(lapply(names(mods),function(nm){m<-mods[[nm]];data.table(model=nm,converged=m$converged,rank=m$rank,terms=length(coef(m)),extreme_fitted=sum(fitted(m)<.001|fitted(m)>.999),AIC=AIC(m))}))
save_csv(diagnostics,"model_diagnostics")
sens_sets <- list(full=p,slack_at_least_minus10=p[pmin(slack_A_min,slack_B_min)>=-10],
  no_prebook=p[prebook_A==0&prebook_B==0],wait_lead_at_most_120=p[abs(wait_A_min-wait_B_min)<=120])
sens <- rbindlist(lapply(names(sens_sets),function(nm){z<-sens_sets[[nm]];m<-suppressWarnings(glm(Y_first_A ~ 0+distance_100m+eta_gap_5min+delta_F+wait_diff_5min+hinge10+hinge0+overdue_diff,data=z,family=binomial()));v<-vcovCL(m,cluster=z$courier_id,type="HC1");b<-coef(m);s<-sqrt(diag(v));data.table(sample=nm,n=nrow(z),couriers=uniqueN(z$courier_id),term=c("overdue_diff","hinge0","wait_diff_5min"),beta=b[c("overdue_diff","hinge0","wait_diff_5min")],se=s[c("overdue_diff","hinge0","wait_diff_5min")],ci_low=b[c("overdue_diff","hinge0","wait_diff_5min")]-1.96*s[c("overdue_diff","hinge0","wait_diff_5min")],ci_high=b[c("overdue_diff","hinge0","wait_diff_5min")]+1.96*s[c("overdue_diff","hinge0","wait_diff_5min")])}))
save_csv(sens,"model_sensitivity")
matrix_vars <- p[,.(distance_100m,eta_gap_5min,delta_F,wait_diff_5min,hinge10,hinge0,overdue_diff)]
cors <- cor(matrix_vars)
save_csv(data.table(variable=rownames(cors),cors),"predictor_correlations")
save_csv(p[,.(variable=c("distance_100m","eta_gap_5min","wait_diff_5min","slack_A_min","slack_B_min"),
  p01=sapply(.SD,quantile,.01),median=sapply(.SD,median),p99=sapply(.SD,quantile,.99)),.SDcols=c("distance_100m","eta_gap_5min","wait_diff_5min","slack_A_min","slack_B_min")],"predictor_support")

# For pairwise deadline conflict, classify by the earlier ETA's slack.
dc <- p[!is.na(near_A)&!is.na(eta_A_first)&near_A!=eta_A_first]
dc[,`:=`(s_early=pmin(slack_A_min,slack_B_min),choose_early=as.integer(Y_first_A==eta_A_first))]
edges <- c(-Inf,-10,-5,-2,0,2,5,10,15,20,30,45,Inf)
labels <- c("<-10","-10 to -5","-5 to -2","-2 to 0","0 to 2","2 to 5","5 to 10","10 to 15","15 to 20","20 to 30","30 to 45",">=45")
dc[,bin:=cut(s_early,breaks=edges,labels=labels,right=FALSE)]
db <- rbindlist(lapply(seq_along(labels),function(i){z<-dc[bin==labels[i]];r<-rate_row(z,z$choose_early);cbind(data.table(bin=labels[i],lower=edges[i],upper=edges[i+1],mid=ifelse(is.finite(edges[i])&is.finite(edges[i+1]),(edges[i]+edges[i+1])/2,NA_real_),n=nrow(z),choose=sum(z$choose_early)),as.data.table(r))}))
save_csv(db,"deadline_bins"); save_csv(db,"figure02a_deadline_bins","source_data")
support <- data.table(group=c("overdue","0–2 min","2–5 min","5–10 min","10–20 min",">=20 min"),n=c(sum(dc$s_early<0),sum(dc$s_early>=0&dc$s_early<2),sum(dc$s_early>=2&dc$s_early<5),sum(dc$s_early>=5&dc$s_early<10),sum(dc$s_early>=10&dc$s_early<20),sum(dc$s_early>=20)))
save_csv(support,"deadline_support")

# Standardize over the same distance–ETA conflict episodes at each x;
# retain observed distance, order seniority and wait lead, set the later ETA margin to 30 min.
orient <- ifelse(dc$eta_A_first==1,1,-1)
deadline_design <- function(x,m) {
  X <- cbind(distance_100m=dc$distance_100m*orient,
    eta_gap_5min=rep((30-x)/5,nrow(dc)),delta_F=dc$delta_F*orient,
    wait_diff_5min=dc$wait_diff_5min*orient,
    hinge10=rep(pmax(0,10-x)/5,nrow(dc)),
    hinge0=rep(pmax(0,-x)/5,nrow(dc)),
    overdue_diff=rep(as.integer(x<0),nrow(dc)))
  X[,names(coef(m)),drop=FALSE]
}
standard_pred <- function(m,V,X){q<-plogis(drop(X%*%coef(m)));grad<-colMeans(X*as.numeric(q*(1-q)));se<-sqrt(drop(t(grad)%*%V%*%grad));p0<-mean(q);c(prob=p0,lo=p0-1.96*se,hi=p0+1.96*se,se=se)}
grid <- rbindlist(lapply(seq(-10,25,by=.5),function(x){a<-standard_pred(md,vc$deadline,deadline_design(x,md));b<-standard_pred(md_smooth,vc$deadline_no_step,deadline_design(x,md_smooth));data.table(slack_min=x,prob=a["prob"],lo=a["lo"],hi=a["hi"],smooth_prob=b["prob"],smooth_lo=b["lo"],smooth_hi=b["hi"],n_standardized=nrow(dc),other_slack_min=30)}))
save_csv(grid,"figure02b_adjusted_deadline","source_data")
contrast <- function(m,V,x1,x0){a<-deadline_design(x1,m);b<-deadline_design(x0,m);q1<-plogis(drop(a%*%coef(m)));q0<-plogis(drop(b%*%coef(m)));p1<-mean(q1);p0<-mean(q0);grad<-colMeans(a*as.numeric(q1*(1-q1))-b*as.numeric(q0*(1-q0)));se<-sqrt(drop(t(grad)%*%V%*%grad));data.table(x1=x1,x0=x0,p1=p1,p0=p0,difference=p1-p0,se=se,ci_low=p1-p0-1.96*se,ci_high=p1-p0+1.96*se,p_value=2*pnorm(-abs((p1-p0)/se)))}
ct <- rbindlist(list(contrast(md,vc$deadline,-2,2),contrast(md,vc$deadline,-5,0),contrast(md_smooth,vc$deadline_no_step,-2,2)))
ct[,model:=c("deadline","deadline","deadline_no_step")]
save_csv(ct,"deadline_contrasts")

# Waiting seniority: compare sign-only FCFS with continuous order-time lead.
wc <- p[!is.na(near_A)&!is.na(order_A_first)&near_A!=order_A_first]
wc[,`:=`(gap_min=abs(wait_A_min-wait_B_min),choose_old=as.integer(Y_first_A==order_A_first))]
wedges <- c(0,2,5,10,15,20,30,45,60,120,Inf)
wlabels <- c("0–2","2–5","5–10","10–15","15–20","20–30","30–45","45–60","60–120",">=120")
wc[,bin:=cut(gap_min,breaks=wedges,labels=wlabels,right=FALSE)]
wb <- rbindlist(lapply(seq_along(wlabels),function(i){z<-wc[bin==wlabels[i]];r<-rate_row(z,z$choose_old);cbind(data.table(bin=wlabels[i],lower=wedges[i],upper=wedges[i+1],mid=ifelse(is.finite(wedges[i+1]),(wedges[i]+wedges[i+1])/2,NA_real_),n=nrow(z),choose=sum(z$choose_old)),as.data.table(r))}))
save_csv(wb,"waiting_bins");save_csv(wb,"figure02c_waiting_bins","source_data")
wgrid <- rbindlist(lapply(seq(0,45,by=.5),function(g){X<-cbind(distance_100m=wc$distance_100m*wc$delta_F,eta_gap_5min=wc$eta_gap_5min*wc$delta_F,delta_F=rep(1,nrow(wc)),wait_diff_5min=rep(g/5,nrow(wc)));a<-standard_pred(mw,vc$waiting,X);data.table(gap_min=g,prob=a["prob"],lo=a["lo"],hi=a["hi"],n_standardized=nrow(wc))}))
save_csv(wgrid,"figure02c_waiting_adjusted","source_data")

# Alternative queue-clock definitions: acceptance and pickup, without changing the primary model.
raw <- fread("all_waybill_info_meituan_0322.csv",select=c("dt","courier_id","order_id","grab_time","is_courier_grabbed"))
raw <- raw[is_courier_grabbed==1,.(dt,courier_id,order_id,grab_time)]
stopifnot(!anyDuplicated(raw,by=c("dt","courier_id","order_id")))
grabA <- raw[p,on=.(dt,courier_id,order_id=order_A),grab_time]
grabB <- raw[p,on=.(dt,courier_id,order_id=order_B),grab_time]
stopifnot(length(grabA)==N,length(grabB)==N,all(!is.na(grabA)&!is.na(grabB)))
alt <- rbindlist(lapply(list(order=c(p$order_A_time,p$order_B_time),accept=c(grabA,grabB),pickup=c(p$fetch_A,p$fetch_B)),function(v){a<-v[seq_len(N)];b<-v[N+seq_len(N)];older<-fifelse(a==b,NA_integer_,as.integer(a<b));z<-p[!is.na(older)];r<-rate_row(z,z$Y_first_A==older[!is.na(older)]);cbind(data.table(n=nrow(z),ties=N-nrow(z)),as.data.table(r))}),idcol="clock")
save_csv(alt,"alternative_queue_clocks")

# Final outcomes for the earlier ordered customer; no realized outcome enters a choice model.
old <- p[!is.na(order_A_first)]
old[,`:=`(overtaken=as.integer(Y_first_A!=order_A_first),
  wait_total_min=ifelse(order_A_first==1,(arrive_A-order_A_time)/60,(arrive_B-order_B_time)/60),
  late_min=ifelse(order_A_first==1,actual_late_A_min,actual_late_B_min),
  old_slack=ifelse(order_A_first==1,slack_A_min,slack_B_min))]
cost <- old[,.(n=.N,median_wait=median(wait_total_min),p90_wait=quantile(wait_total_min,.9),median_late=median(late_min),p90_late=quantile(late_min,.9),p99_late=quantile(late_min,.99),late_count=sum(late_min>0)),by=overtaken]
for(i in seq_len(nrow(cost))){z<-old[overtaken==cost$overtaken[i]];r<-rate_row(z,z$late_min>0);cost[i,`:=`(late_rate=r$rate,late_ci_low=r$lo,late_ci_high=r$hi)]}
save_csv(cost,"earlier_order_costs")
ec <- rbindlist(lapply(c(0L,1L),function(g){z<-old[overtaken==g];rbindlist(lapply(seq(0,30,by=1),function(t){r<-rate_row(z,z$late_min<=t);cbind(data.table(overtaken=g,late_min=t,n=nrow(z)),as.data.table(r))}))}))
save_csv(ec,"figure02d_lateness_ecdf","source_data")
wait_ec <- rbindlist(lapply(c(0L,1L),function(g){z<-old[overtaken==g];rbindlist(lapply(seq(0,120,by=2),function(t){r<-rate_row(z,z$wait_total_min<=t);cbind(data.table(overtaken=g,wait_min=t,n=nrow(z)),as.data.table(r))}))}))
save_csv(wait_ec,"actual_wait_ecdf")
old[,state:=fcase(old_slack<0,"Overdue",old_slack<10,"0–10 min",old_slack<20,"10–20 min",default=">=20 min")]
state_cost <- old[,.(n=.N,late_rate=mean(late_min>0),median_wait=median(wait_total_min),p90_wait=quantile(wait_total_min,.9)),by=.(state,overtaken)]
save_csv(state_cost,"cost_by_initial_deadline")
context <- rbindlist(lapply(c("Overdue","0–10 min","10–20 min",">=20 min"),function(st){z<-dc[fcase(s_early<0,"Overdue",s_early<10,"0–10 min",s_early<20,"10–20 min",default=">=20 min")==st];r<-rate_row(z,z$choose_early);cbind(data.table(context=st,n=nrow(z)),as.data.table(r))}))
save_csv(context,"deadline_context_conflict")

# Repeated orders create dependence beyond courier clustering only if an order crosses riders; verify.
order_index <- rbindlist(list(p[,.(order_id=order_A,courier_id,episode_id)],p[,.(order_id=order_B,courier_id,episode_id)]))
reuse <- order_index[,.(episodes=.N,riders=uniqueN(courier_id)),by=order_id]
save_csv(data.table(reused_orders=sum(reuse$episodes>1),max_episodes=max(reuse$episodes),cross_rider_reuse=sum(reuse$riders>1)),"order_reuse_diagnostic")
saveRDS(list(models=mods,vcov=vc),file.path(out,"diagnostics","models_private.rds"))
if(requireNamespace("writexl",quietly=TRUE)) {
  workbook_tables <- c("rules","rule_conflicts","model_results","model_diagnostics",
    "deadline_bins","deadline_contrasts","waiting_bins","earlier_order_costs",
    "alternative_queue_clocks","model_sensitivity")
  wb <- setNames(lapply(workbook_tables,function(nm) as.data.frame(fread(file.path(out,"tables",paste0(nm,".csv"))))),workbook_tables)
  writexl::write_xlsx(wb,file.path(out,"phase3_summary.xlsx"))
}
writeLines(capture.output(sessionInfo()),file.path(out,"diagnostics","session_info.txt"))
cat("Phase 3 revision analysis complete.\n")
