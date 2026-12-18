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
	Now = CurrentSessionDate();
	Today = BegOfDay(Now);
	NearLimit = EndOfDay(Today + 2 * 86400); // Mở rộng thêm 2 ngày tới


	Query = New Query;
	Query.Text =
	"SELECT
	|	SUM(Sales.VehiclesSoldTurnover) AS SoldCount,
	|	SUM(Sales.SalesAmountTurnover) AS SalesAmount
	|FROM
	|	AccumulationRegister.SalesResults.Turnovers(, , ) AS Sales
	|;
	|SELECT
	|	COUNT(Demands.Ref) AS OpenDemands
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	NOT Demands.DeletionMark
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Won)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Lost)
	|;
	|SELECT
	|	COUNT(Tasks.Ref) AS OverdueTasks
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	NOT Tasks.DeletionMark
	|	AND Tasks.Status IN (VALUE(Enum.TaskStatus.Pending), VALUE(Enum.TaskStatus.InProgress))
	|	AND Tasks.DueAt < &Now
	|;
	|SELECT
	|    Res.BaseDeposit AS DepositDoc,
	|    Res.Vehicle AS Vehicle,
	|    Dep.Customer AS Customer,
	|    Dep.ExpiresOn AS ExpiresOn,
	|    CASE WHEN Dep.ExpiresOn < &Now THEN TRUE ELSE FALSE END AS IsOverdue
	|FROM
	|    AccumulationRegister.ActiveReservations.Balance(, ) AS Res
	|        INNER JOIN Document.VehicleDeposit AS Dep
	|        ON Res.BaseDeposit = Dep.Ref
	|WHERE
	|    Res.ReservedQuantityBalance > 0
	|    AND Dep.ExpiresOn <= &NearLimit
	|ORDER BY
	|    Dep.ExpiresOn ASC;
	|SELECT
	|	Sales.Model AS Model,
	|	SUM(Sales.SalesAmountTurnover) AS SalesAmount
	|FROM
	|	AccumulationRegister.SalesResults.Turnovers(, , ) AS Sales
	|GROUP BY
	|	Sales.Model
	|ORDER BY
	|	SalesAmount DESC
	|;
	|SELECT
	|	Sales.Consultant AS Consultant,
	|	SUM(Sales.SalesAmountTurnover) AS SalesAmount
	|FROM
	|	AccumulationRegister.SalesResults.Turnovers(, , ) AS Sales
	|GROUP BY
	|	Sales.Consultant
	|ORDER BY
	|	SalesAmount DESC";
	Query.SetParameter("Now", Now);
	Query.SetParameter("Today", Today);
	Query.SetParameter("NearLimit", NearLimit);

	Results = Query.ExecuteBatch();
	S1 = Results[0].Select();
	KPISoldCount = ?(S1.Next() And ValueIsFilled(S1.SoldCount), S1.SoldCount, 0);
	KPISalesAmount = ?(ValueIsFilled(S1.SalesAmount), S1.SalesAmount, 0);

	S2 = Results[1].Select();
	KPIOpenDemands = ?(S2.Next() And ValueIsFilled(S2.OpenDemands), S2.OpenDemands, 0);

	S3 = Results[2].Select();
	KPIOverdueTasks = ?(S3.Next() And ValueIsFilled(S3.OverdueTasks), S3.OverdueTasks, 0);

	ExpiringDeposits.Load(Results[3].Unload());


	SalesByModelChart.Clear();
	SalesByModelChart.ChartType = ChartType.Column;
	SalesByModelChart.ShowLegend = False;
	SerModel = SalesByModelChart.Series.Add("Doanh số (VNĐ)");
	SelModel = Results[4].Select();
	While SelModel.Next() Do
		Pt = SalesByModelChart.Points.Add(String(SelModel.Model));
		SalesByModelChart.SetValue(Pt, SerModel, SelModel.SalesAmount);
	EndDo;

	SalesByConsultantChart.Clear();
	SalesByConsultantChart.ChartType = ChartType.Bar;
	SalesByConsultantChart.ShowLegend = False;
	SerCons = SalesByConsultantChart.Series.Add("Doanh số (VNĐ)");
	SelCons = Results[5].Select();
	While SelCons.Next() Do
		Pt = SalesByConsultantChart.Points.Add(String(SelCons.Consultant));
		SalesByConsultantChart.SetValue(Pt, SerCons, SelCons.SalesAmount);
	EndDo;
EndProcedure

&AtClient
Procedure ExpiringDepositsSelection(Item, SelectedRow, Field, StandardProcessing)
	CurrentRow = Items.ExpiringDeposits.CurrentData;
	If CurrentRow = Undefined Or Not ValueIsFilled(CurrentRow.DepositDoc) Then
		Return;
	EndIf;
	OpenForm("Document.VehicleDeposit.ObjectForm", New Structure("Key", CurrentRow.DepositDoc));
EndProcedure

&AtClient
Procedure OpenSelectedDeposit()
    CurrentRow = Items.ExpiringDeposits.CurrentData;
    If CurrentRow = Undefined Or Not ValueIsFilled(CurrentRow.DepositDoc) Then
        ShowMessageBox(Undefined, "Vui lòng chọn một phiếu đặt cọc trong bảng.");
        Return;
    EndIf;
    OpenForm("Document.VehicleDeposit.ObjectForm", New Structure("Key", CurrentRow.DepositDoc));
EndProcedure

