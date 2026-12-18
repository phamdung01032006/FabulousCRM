&AtClient
Procedure DemandOnChange(Item)
	FillDemandAtServer();
EndProcedure

&AtServer
Procedure FillDemandAtServer()
	If Not ValueIsFilled(Object.Demand) Then
		Return;
	EndIf;
	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Customer AS Customer,
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef";
	Query.SetParameter("DemandRef", Object.Demand);
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Object.Customer = Selection.Customer;
		If Not ValueIsFilled(Object.Consultant) Then
			Object.Consultant = Selection.AssignedEmployee;
		EndIf;
	EndIf;
EndProcedure

&AtClient
Procedure VehicleOnChange(Item)
	FillVehiclePriceAtServer();
EndProcedure

&AtServer
Procedure FillVehiclePriceAtServer()
	If Not ValueIsFilled(Object.Vehicle) Then
		Return;
	EndIf;
	State = SalesValidationService.GetVehicleState(Object.Vehicle);
	If State.ListPrice > 0 And Object.AgreedPrice <= 0 Then
		Object.AgreedPrice = State.ListPrice;
	EndIf;
EndProcedure

&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	If Object.MinDepositApplied <= 0 Then
	    Object.MinDepositApplied = Constants.MinimumDepositAmount.Get();
	EndIf;

	If Not AccessControlService.IsManagerRole() Then
	    Items.MoneyConfirmed.Enabled = False;
	    Items.MoneyConfirmed.ToolTip = "Chỉ Quản lý kinh doanh được xác nhận đã nhận tiền cọc.";
	EndIf;
EndProcedure
