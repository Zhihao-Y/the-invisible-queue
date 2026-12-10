library(data.table)
root <- "outputs/phase3_revision"
read <- function(n,sub="tables") fread(file.path(root,sub,paste0(n,".csv")))
p <- fread("data/processed/two_order_episodes.csv.gz")
r <- read("rules");c <- read("rule_conflicts");b <- read("deadline_bins");m <- read("model_results")
stopifnot(nrow(r)==3L,all(r$n+r$ties==nrow(p)),all(r$follow+r$against==r$n))
stopifnot(all(c$choose_1+c$choose_2==c$n),all(c$rate>=c$lo&c$rate<=c$hi))
stopifnot(sum(b$n)==c[rule_1=="Nearest first"&rule_2=="Earlier ETA first",n])
stopifnot(all(m$ci_low<=m$beta&m$beta<=m$ci_high),all(is.finite(m$beta)))
stopifnot(all(m$n==nrow(p)),all(m$couriers==uniqueN(p$courier_id)))
d <- read("deadline_contrasts")
stopifnot(all(abs(d$difference-(d$p1-d$p0))<1e-12),all(d$ci_low<d$difference&d$difference<d$ci_high))
stopifnot(all(c("rate","lo","hi","n")%in%names(read("figure02a_deadline_bins","source_data"))))
# Each choice-model predictor reverses sign if the same two orders swap labels.
q <- p[1:1000]
design <- function(da,db,sa,sb,ta,tb,wa,wb) cbind(
  distance=(db-da)*10,eta=(sb-sa)/5,seniority=sign(tb-ta),wait=(wa-wb)/5,
  hinge10=(pmax(0,10-sa)-pmax(0,10-sb))/5,
  hinge0=(pmax(0,-sa)-pmax(0,-sb))/5,
  overdue=as.integer(sa<0)-as.integer(sb<0))
v1 <- with(q,design(d_start_A_km,d_start_B_km,slack_A_min,slack_B_min,order_A_time,order_B_time,wait_A_min,wait_B_min))
v2 <- with(q,design(d_start_B_km,d_start_A_km,slack_B_min,slack_A_min,order_B_time,order_A_time,wait_B_min,wait_A_min))
stopifnot(isTRUE(all.equal(v2,-v1,tolerance=1e-12)))
cat("Phase 3 revised accounting, interval and output checks passed.\n")
