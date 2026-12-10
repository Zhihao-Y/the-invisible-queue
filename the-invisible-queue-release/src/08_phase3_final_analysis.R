# Final Phase 3 additions only. Run after 05; no counterfactual travel-time work.
suppressPackageStartupMessages({library(data.table);library(sandwich)})
out <- "outputs/phase3_revision"
tab <- function(x,n,sub="tables") fwrite(x,file.path(out,sub,paste0(n,".csv")))
p <- fread("data/processed/two_order_episodes.csv.gz")
raw <- fread("all_waybill_info_meituan_0322.csv",select=c("dt","order_id","courier_id","is_courier_grabbed","arrive_time","estimate_arrived_time","platform_order_time","fetch_time"))
accepted <- raw[is_courier_grabbed==1]
stopifnot(!anyDuplicated(accepted,by=c("dt","order_id")))
valid <- accepted[arrive_time>0 & estimate_arrived_time>0 & arrive_time>=fetch_time & fetch_time>=platform_order_time]
valid[,deviation_min:=(arrive_time-estimate_arrived_time)/60]
two <- unique(rbindlist(list(
  p[,.(dt,order_id=order_A)],p[,.(dt,order_id=order_B)])),by=c("dt","order_id"))
two <- valid[two,on=.(dt,order_id),nomatch=0]
stopifnot(uniqueN(two,by=c("dt","order_id"))==nrow(two))
cuts <- c(-Inf,-60,-40,-30,-20,-10,-5,0,5,10,20,30,40,60,Inf)
summary_one <- function(z,label) {
  x<-z$deviation_min
  data.table(sample=label,n=nrow(z),on_time=sum(x<=0),on_time_rate=mean(x<=0),
    early5=mean(x<=-5),early10=mean(x<=-10),early20=mean(x<=-20),
    late=mean(x>0),late5=mean(x>5),late10=mean(x>10),late20=mean(x>20),
    mean=mean(x),min=min(x),p01=quantile(x,.01),p05=quantile(x,.05),
    p25=quantile(x,.25),median=median(x),p75=quantile(x,.75),
    p95=quantile(x,.95),p99=quantile(x,.99),max=max(x),
    plotted=sum(x>=-60 & x<60),below_minus60=sum(x< -60),at_or_above60=sum(x>=60))
}
overall <- rbindlist(list(summary_one(valid,"All completed independent orders"),summary_one(two,"Unique orders in two-order episodes")))
tab(overall,"delivery_deviation_summary")
hist <- valid[deviation_min>=-60 & deviation_min<60,.(count=.N),by=.(bin_left=floor(deviation_min))]
hist <- merge(data.table(bin_left=-60:59),hist,by="bin_left",all.x=TRUE)
hist[is.na(count),count:=0L]
hist[,`:=`(bin_right=bin_left+1,bin_mid=bin_left+.5,share=count/nrow(valid),period=ifelse(bin_left<0,"Before ETA","At or after ETA"))]
tab(hist,"delivery_deviation_histogram","source_data")

# Existing signed-slack models. Re-standardize with the observed ETA gap held fixed.
fits <- readRDS(file.path(out,"diagnostics/models_private.rds"))
dc <- p[abs(delta_D_km)>1e-9 & eta_A!=eta_B & sign(delta_D_km)!=sign(delta_slack_min)]
# Cross-check with the saved conflict denominator.
conf <- fread(file.path(out,"tables/rule_conflicts.csv"))
stopifnot(nrow(dc)==conf[rule_1=="Nearest first" & rule_2=="Earlier ETA first",n])
dc[,`:=`(orient=ifelse(eta_A<eta_B,1,-1),eta_gap=abs(slack_A_min-slack_B_min),
  choose_early=as.integer(Y_first_A==as.integer(eta_A<eta_B)))]
base_x <- function(x) { # x = t0 - earlier ETA, minutes; later ETA is x - observed gap
  se <- -x;sl <- se+dc$eta_gap
  cbind(distance_100m=dc$delta_D_km*10*dc$orient,
    eta_gap_5min=dc$eta_gap/5,delta_F=dc$delta_F*dc$orient,
    wait_diff_5min=(dc$wait_A_min-dc$wait_B_min)/5*dc$orient,
    hinge10=(pmax(0,10-se)-pmax(0,10-sl))/5,
    hinge0=(pmax(0,-se)-pmax(0,-sl))/5,
    overdue_diff=as.integer(se<0)-as.integer(sl<0))
}
sp_basis <- function(x) splines::ns(x,knots=c(-20,-10,0),Boundary.knots=c(-60,20))
add_sp <- function(z){a<-sp_basis(-z$slack_A_min);b<-sp_basis(-z$slack_B_min);for(j in seq_len(ncol(a)))z[[paste0("sp",j)]]<-a[,j]-b[,j];z}
p[,`:=`(distance_100m=delta_D_km*10,wait_diff_5min=(wait_A_min-wait_B_min)/5)]
p <- add_sp(p)
sp_terms <- paste0("sp",seq_len(ncol(sp_basis(0))))
form <- as.formula(paste("Y_first_A~0+distance_100m+delta_F+wait_diff_5min+",paste(sp_terms,collapse="+")))
ms <- suppressWarnings(glm(form,data=p,family=binomial()))
models <- list(deadline_step=fits$models$deadline,deadline_continuous=fits$models$deadline_no_step,deadline_spline=ms)
vcs <- list(deadline_step=fits$vcov$deadline,deadline_continuous=fits$vcov$deadline_no_step,deadline_spline=vcovCL(ms,cluster=p$courier_id,type="HC1"))
sp_x <- function(x){se<- -x;sl<-se+dc$eta_gap;a<-sp_basis(rep(x,nrow(dc)));b<-sp_basis(x-dc$eta_gap);X<-base_x(x)[,c("distance_100m","delta_F","wait_diff_5min"),drop=FALSE];for(j in seq_len(ncol(a)))X<-cbind(X,setNames(data.frame(a[,j]-b[,j]),paste0("sp",j)));as.matrix(X)}
design <- function(nm,x){m<-models[[nm]];X<-if(nm=="deadline_spline")sp_x(x) else base_x(x);X[,names(coef(m)),drop=FALSE]}
predict_std <- function(nm,x){m<-models[[nm]];V<-vcs[[nm]];X<-design(nm,x);q<-plogis(drop(X%*%coef(m)));g<-colMeans(X*as.numeric(q*(1-q)));se<-sqrt(drop(t(g)%*%V%*%g));v<-mean(q);c(prob=v,lo=v-1.96*se,hi=v+1.96*se)}
model_grid <- rbindlist(lapply(names(models),function(nm)rbindlist(lapply(seq(-30,10,by=.5),function(x){r<-predict_std(nm,x);data.table(model=nm,deadline_state_min=x,prob=r["prob"],lo=r["lo"],hi=r["hi"],n=nrow(dc))}))))
tab(model_grid,"figure02b_adjusted_deadline_final","source_data")
contrast <- function(nm,a,b){m<-models[[nm]];V<-vcs[[nm]];X1<-design(nm,a);X0<-design(nm,b);q1<-plogis(drop(X1%*%coef(m)));q0<-plogis(drop(X0%*%coef(m)));g<-colMeans(X1*as.numeric(q1*(1-q1))-X0*as.numeric(q0*(1-q0)));se<-sqrt(drop(t(g)%*%V%*%g));d<-mean(q1)-mean(q0);data.table(model=nm,after_min=a,before_min=b,p_after=mean(q1),p_before=mean(q0),difference=d,se_cluster=se,ci_low=d-1.96*se,ci_high=d+1.96*se,n=nrow(dc))}
contrasts <- rbindlist(lapply(names(models),function(nm)rbindlist(list(contrast(nm,2,-2),contrast(nm,5,-5)))))
tab(contrasts,"deadline_contrasts_final")
bins <- fread(file.path(out,"tables/deadline_bins.csv"))
bins[,`:=`(signed_lower=-upper,signed_upper=-lower,signed_mid=-mid)]
tab(bins,"figure02a_deadline_bins_final","source_data")

# Accumulated-priority fit on exactly the plotted conflict cohort (0 <= gap <45).
wc <- p[abs(delta_D_km)>1e-9 & delta_F!=0 & sign(delta_D_km)!=sign(delta_F)]
wc[,`:=`(gap=abs(wait_A_min-wait_B_min),choose_old=as.integer(Y_first_A==as.integer(delta_F>0)),
  dist_old=delta_D_km*10*delta_F,eta_old=delta_slack_min/5*delta_F,
  any_prebook=prebook_A==1 | prebook_B==1)]
wc <- wc[gap>=0 & gap<45]
wait_basis <- function(x)splines::ns(x,knots=c(5,15,30),Boundary.knots=c(0,45))
wa <- wait_basis(wc$gap);for(j in seq_len(ncol(wa)))wc[[paste0("wsp",j)]]<-wa[,j]
wterms <- paste0("wsp",seq_len(ncol(wa)))
wf <- as.formula(paste("choose_old~dist_old+eta_old+",paste(wterms,collapse="+")))
wm <- suppressWarnings(glm(wf,data=wc,family=binomial()))
wn <- suppressWarnings(glm(wf,data=wc[any_prebook==FALSE],family=binomial()))
wv <- vcovCL(wm,cluster=wc$courier_id,type="HC1");wnv <- vcovCL(wn,cluster=wc[any_prebook==FALSE]$courier_id,type="HC1")
wait_pred <- function(m,V,z,x,label){nd<-as.data.frame(z[,.(dist_old,eta_old)]);bb<-wait_basis(rep(x,nrow(z)));for(j in seq_len(ncol(bb)))nd[[paste0("wsp",j)]]<-bb[,j];X<-model.matrix(delete.response(terms(m)),nd);q<-plogis(drop(X%*%coef(m)));g<-colMeans(X*as.numeric(q*(1-q)));se<-sqrt(drop(t(g)%*%V%*%g));pr<-mean(q);data.table(model=label,gap_min=x,prob=pr,lo=pr-1.96*se,hi=pr+1.96*se,n=nrow(z))}
wg <- rbindlist(lapply(seq(0,44.5,by=.5),function(x)rbindlist(list(wait_pred(wm,wv,wc,x,"All non-prebook and prebook"),wait_pred(wn,wnv,wc[any_prebook==FALSE],x,"Exclude prebook")))))
tab(wg,"figure02c_waiting_nonlinear","source_data")
wb <- fread(file.path(out,"tables/waiting_bins.csv"))[is.finite(mid)&upper<=45]
tab(wb,"figure02c_waiting_bins_final","source_data")
tab(data.table(model=c("All","Exclude prebook"),n=c(nrow(wc),nrow(wc[any_prebook==FALSE])),couriers=c(uniqueN(wc$courier_id),uniqueN(wc[any_prebook==FALSE]$courier_id)),AIC=c(AIC(wm),AIC(wn)),prebook_definition="Either order has source is_prebook = 1"),"waiting_nonlinear_diagnostic")

if(requireNamespace("writexl",quietly=TRUE)){
  names<-c("rules","rule_conflicts","model_results","deadline_bins","waiting_bins","earlier_order_costs","delivery_deviation_summary","deadline_contrasts_final","waiting_nonlinear_diagnostic")
  book<-setNames(lapply(names,function(nm)as.data.frame(fread(file.path(out,"tables",paste0(nm,".csv"))))),names)
  writexl::write_xlsx(book,file.path(out,"phase3_summary.xlsx"))
}
cat("Final Phase 3 additions complete.\n")
