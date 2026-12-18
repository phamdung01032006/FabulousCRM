&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	RefreshDashboardAtServer();
EndProcedure

&AtClient
Procedure RefreshDashboard(Command)
	RefreshDashboardAtServer();
EndProcedure

&AtServer
Procedure RefreshDashboardAtServer()
	Emp = AccessControlService.CurrentEmployee();
	IsMgr = AccessControlService.IsManagerRole();
	Now = CurrentSessionDate();
	EndToday = EndOfDay(Now);

	Query = New Query;
	Query.Text =
	"SELECT
	|	COUNT(Demands.Ref) AS TotalOpen,
	|	SUM(CASE WHEN Demands.Stage = VALUE(Enum.DemandStatus.WaitingForVehicle) THEN 1 ELSE 0 END) AS TotalWaiting
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	NOT Demands.DeletionMark
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Won)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Lost)
	|	AND (&IsMgr = TRUE OR Demands.AssignedEmployee = &Emp)
	|;
	|SELECT
	|    Tasks.Ref AS Task,
	|    Tasks.Demand AS Demand,
	|    Tasks.RelatedVehicle AS RelatedVehicle,
	|    Tasks.Reason AS Reason,
	|    Tasks.DueAt AS DueAt,
	|    Tasks.Status AS Status,
	|    CASE WHEN Tasks.DueAt < &Now THEN TRUE ELSE FALSE END AS IsOverdue
	|FROM
	|    Catalog.Caretasks AS Tasks
	|WHERE
	|    NOT Tasks.DeletionMark
	|    AND Tasks.Status IN (VALUE(Enum.TaskStatus.Pending), VALUE(Enum.TaskStatus.InProgress))
	|    AND (&IsMgr = TRUE OR Tasks.AssignedEmployee = &Emp)
	|ORDER BY
	|    Tasks.DueAt ASC
	|;
	|SELECT
	|	Demands.Stage AS Stage,
	|	COUNT(Demands.Ref) AS Qty
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	NOT Demands.DeletionMark
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Won)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Lost)
	|	AND (&IsMgr = TRUE OR Demands.AssignedEmployee = &Emp)
	|GROUP BY
	|	Demands.Stage";
	Query.SetParameter("Emp", Emp);
	Query.SetParameter("IsMgr", IsMgr);
	Query.SetParameter("Now", Now);


	Results = Query.ExecuteBatch();
	DemSel = Results[0].Select();
	If DemSel.Next() Then
		KPIOpenDemands = ?(ValueIsFilled(DemSel.TotalOpen), DemSel.TotalOpen, 0);
		KPIWaitingDemands = ?(ValueIsFilled(DemSel.TotalWaiting), DemSel.TotalWaiting, 0);
	Else
		KPIOpenDemands = 0;
		KPIWaitingDemands = 0;
	EndIf;

	TasksTable = Results[1].Unload();
	TaskList.Load(TasksTable);

	TodayCount = 0;
	OverdueCount = 0;
	For Each Row In TasksTable Do
		If ValueIsFilled(Row.DueAt) Then
			If Row.DueAt < Now Then
				OverdueCount = OverdueCount + 1;
			EndIf;
			If Row.DueAt <= EndToday Then
				TodayCount = TodayCount + 1;
			EndIf;
		EndIf;
	EndDo;
	KPITodayTasks = TodayCount;
	KPIOverdueTasks = OverdueCount;
	
	
	DemandStageChart.Clear();
	DemandStageChart.ChartType = ChartType.Pie;
	DemandStageChart.ShowLegend = True;
	DemandStageChart.LabelType = ChartLabelType.Value;
	Pt = DemandStageChart.Points.Add("Số nhu cầu");
	StageSel = Results[2].Select();
	While StageSel.Next() Do
		NhanSeries = String(StageSel.Stage) + " (" + StageSel.Qty + ")";
		Ser = DemandStageChart.Series.Add(NhanSeries);
		DemandStageChart.SetValue(Pt, Ser, StageSel.Qty);
	EndDo;
EndProcedure

&AtClient
Procedure TaskListSelection(Item, SelectedRow, Field, StandardProcessing)
    OpenSelectedTask();
EndProcedure

&AtClient
Procedure OpenTask(Command)
    OpenSelectedTask();
EndProcedure

&AtClient
Procedure OpenDemand(Command)
    CurrentRow = Items.TaskList.CurrentData;
    If CurrentRow = Undefined Or Not ValueIsFilled(CurrentRow.Demand) Then
        Return;
    EndIf;
    OpenForm("Catalog.PurchaseDemands.ObjectForm", New Structure("Key", CurrentRow.Demand));
EndProcedure

&AtClient
Procedure OpenSelectedTask()
    CurrentRow = Items.TaskList.CurrentData;
    If CurrentRow = Undefined Or Not ValueIsFilled(CurrentRow.Task) Then
        Return;
    EndIf;
    OpenForm("Catalog.Caretasks.ObjectForm", New Structure("Key", CurrentRow.Task));
EndProcedure

