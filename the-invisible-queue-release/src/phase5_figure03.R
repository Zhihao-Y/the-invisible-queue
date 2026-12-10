options(stringsAsFactors=FALSE)
lib <- Sys.getenv("CEC4000_R_LIB",unset="")
if(nzchar(lib)) .libPaths(c(lib,.libPaths()))
suppressPackageStartupMessages({library(ggplot2);library(gridExtra);library(grid);library(ragg);library(svglite)})
args <- commandArgs(trailingOnly=TRUE)
out <- if(length(args)) args[1] else "phase5_work/outputs"
src <- file.path(out,"source_data")
g <- read.csv(file.path(src,"figure03_competition_grid.csv"))
for(k in c("support_a","support_b","support_c")) g[[k]] <- g[[k]]=="True"
b <- read.csv(file.path(src,"figure03_boundaries.csv"))
goal <- read.csv(file.path(src,"figure03d_goal_conflict.csv"))
P <- c(blue="#659DB5",yellow="#F2C94C",green="#83B579",gold="#D5A32D",
 forest="#477D63",deep="#426D88",cream="#F9E9AE",lightgreen="#C6DCA3",
 lightblue="#C0DCE7",text="#34443D",grey="#849087",grid="#E5E9E2",white="#FFFFFF")
theme_set(theme_classic(base_size=7,base_family="Helvetica")+
 theme(axis.line=element_line(linewidth=.3,colour=P["text"]),axis.ticks=element_line(linewidth=.3,colour=P["text"]),
 axis.text=element_text(size=6.5,colour=P["text"]),axis.title=element_text(size=7,colour=P["text"]),
 plot.title=element_text(face="bold",size=8,colour=P["text"],margin=margin(b=2)),
 plot.subtitle=element_text(size=6.1,colour=P["text"]),plot.tag=element_text(face="bold",size=9,colour=P["text"]),
 plot.tag.position=c(0,1),plot.margin=margin(6,7,5,5),legend.title=element_blank(),
 legend.text=element_text(size=6,colour=P["text"]),legend.key.size=unit(3,"mm"),
 legend.position="none",legend.box.margin=margin(0,0,0,0)))
xy <- list(scale_x_continuous(breaks=c(0,400,800,1200),expand=c(0,0)),
 scale_y_continuous(breaks=c(0,2,4,6,8),expand=c(0,0)),
 coord_cartesian(xlim=c(0,1200),ylim=c(0,8),expand=FALSE),
 labs(x="Additional distance (m)",y="Predicted tardiness avoided (min)"))
theme_xy <- theme(legend.position="none")

# All tiles with inadequate local two-dimensional support remain white.
ga <- g[g$support_a,];ga$winner <- ifelse(ga$p_M2>=.5,"Commitment","Efficiency")
ba <- b[b$curve %in% c("M1 fixed","M2 nonlinear"),]
pa <- ggplot(ga,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=winner),width=25,height=.1,alpha=.68)+
 geom_line(data=ba,aes(x=additional_distance_m,y=tardiness_avoided_min,colour=curve,linetype=curve),linewidth=.65,inherit.aes=FALSE)+
 scale_fill_manual(values=c(Commitment=unname(P["cream"]),Efficiency=unname(P["lightblue"])),drop=FALSE)+
 scale_colour_manual(values=c("M1 fixed"=unname(P["grey"]),"M2 nonlinear"=unname(P["gold"])))+
 scale_linetype_manual(values=c("M1 fixed"="dashed","M2 nonlinear"="solid"))+
 guides(fill=guide_legend(order=1,nrow=1),colour=guide_legend(order=2,nrow=1),linetype="none")+
 xy+labs(tag="a",title="Nonlinear trade-offs",subtitle="Dashed M1; solid M2 | FCFS supports commitment")+theme_xy

gb <- g[g$support_b,];gb$class_b <- factor(gb$class_b,
 levels=c("Efficiency in both","Reversal","Commitment in both"),
 labels=c("Efficiency in both","Predicted reversal","Commitment in both"))
bb <- b[grepl("^Deadline",b$curve),]
pb <- ggplot(gb,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=class_b),width=25,height=.1,alpha=.72)+
 geom_line(data=bb,aes(x=additional_distance_m,y=tardiness_avoided_min,colour=curve,linetype=curve),linewidth=.64,inherit.aes=FALSE)+
 scale_fill_manual(values=c("Efficiency in both"=unname(P["lightblue"]),"Predicted reversal"=unname(P["lightgreen"]),"Commitment in both"=unname(P["cream"])),drop=FALSE)+
 scale_colour_manual(values=c("Deadline -15.3 min"=unname(P["deep"]),"Deadline -8.7 min"=unname(P["gold"])))+
 scale_linetype_manual(values=c("Deadline -15.3 min"="dashed","Deadline -8.7 min"="solid"))+
 guides(fill=guide_legend(order=1,nrow=1),colour=guide_legend(order=2,nrow=1),linetype="none")+
 xy+labs(tag="b",title="Deadline-dependent competition",subtitle="Dashed -15.3; solid -8.7 min to earlier ETA")+theme_xy

gc <- g[g$support_c,];gc$class_c <- factor(gc$class_c,
 levels=c("Efficiency in both","FCFS changes predicted winner","Commitment in both"),
 labels=c("Efficiency in both","FCFS changes winner","Commitment in both"))
bc <- b[grepl("^FCFS",b$curve),]
pc <- ggplot(gc,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=class_c),width=25,height=.1,alpha=.72)+
 geom_line(data=bc,aes(x=additional_distance_m,y=tardiness_avoided_min,colour=curve,linetype=curve),linewidth=.64,inherit.aes=FALSE)+
 scale_fill_manual(values=c("Efficiency in both"=unname(P["lightblue"]),"FCFS changes winner"=unname(P["lightgreen"]),"Commitment in both"=unname(P["cream"])),drop=FALSE)+
 scale_colour_manual(values=c("FCFS supports commitment"=unname(P["forest"]),"FCFS supports efficiency"=unname(P["green"])))+
 scale_linetype_manual(values=c("FCFS supports commitment"="solid","FCFS supports efficiency"="dashed"))+
 guides(fill=guide_legend(order=1,nrow=1),colour=guide_legend(order=2,nrow=1),linetype="none")+
 xy+labs(tag="c",title="FCFS and priority claims",subtitle="Solid supports commitment; dashed supports efficiency")+theme_xy

goal$type <- factor(goal$type,levels=rev(goal$type),labels=rev(c("Observed","M4 fitted","M4, D/F/W neutral")))
pd <- ggplot(goal,aes(y=type,x=probability))+
 geom_vline(xintercept=.5,linetype="dashed",linewidth=.3,colour=P["grey"])+
 geom_errorbar(aes(xmin=ci_low,xmax=ci_high),width=.12,linewidth=.5,colour=P["gold"],orientation="y")+
 geom_point(size=2.2,shape=21,fill=P["yellow"],colour=P["gold"],stroke=.45)+
 geom_text(aes(label=sprintf("%.1f%%",100*probability)),nudge_y=.21,size=2.3,colour=P["text"])+
 scale_x_continuous(limits=c(.45,.9),breaks=c(.5,.6,.7,.8,.9),labels=c("50","60","70","80","90"),expand=c(0,0))+
 labs(tag="d",title="Competing commitment goals",subtitle="Total tardiness versus late-order count (n = 1,896)",
 x="Choose minimum total tardiness (%)",y=NULL)+
 theme(axis.line.y=element_blank(),axis.ticks.y=element_blank(),legend.position="none")

fig <- arrangeGrob(pa,pb,pc,pd,ncol=2,widths=c(1,1),heights=c(1,1))
base <- file.path(out,"figure03_principle_competition_space")
w <- 183/25.4;h <- 152/25.4
svglite::svglite(paste0(base,".svg"),width=w,height=h);grid.newpage();grid.draw(fig);dev.off()
grDevices::pdf(paste0(base,".pdf"),width=w,height=h,family="Helvetica",useDingbats=FALSE);grid.newpage();grid.draw(fig);dev.off()
ragg::agg_png(paste0(base,".png"),width=w,height=h,units="in",res=300,background="white");grid.newpage();grid.draw(fig);dev.off()
cat("Exported",base,"\n")
