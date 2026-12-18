&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	FillDepositDetailsAtServer();
EndProcedure

&AtClient
Procedure BaseDepositOnChange(Item)
	FillDepositDetailsAtServer();
EndProcedure

&AtServer
Procedure FillDepositDetailsAtServer()
	If Not ValueIsFilled(Object.BaseDeposit) Then
		InfoCustomer = Catalogs.Customers.EmptyRef();
		InfoVehicle = Catalogs.Vehicles.EmptyRef();
		InfoDepositAmount = 0;
		Return;
	EndIf;
	Query = New Query;
	Query.Text =
	"SELECT
	|	Doc.Customer AS Customer,
	|	Doc.Vehicle AS Vehicle,
	|	Doc.DepositAmount AS DepositAmount
	|FROM
	|	Document.VehicleDeposit AS Doc
	|WHERE
	|	Doc.Ref = &BaseDeposit";
	Query.SetParameter("BaseDeposit", Object.BaseDeposit);
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		InfoCustomer = Selection.Customer;
		InfoVehicle = Selection.Vehicle;
		InfoDepositAmount = Selection.DepositAmount;
	EndIf;
EndProcedure

&AtClient
Procedure OnOpen(Cancel)
    UpdateLossReasonVisibility();
EndProcedure

&AtClient
Procedure DemandContinuesOnChange(Item)
    UpdateLossReasonVisibility();
EndProcedure

&AtClient
Procedure UpdateLossReasonVisibility()
    NeedLossReason = Not Object.DemandContinues;
    Items.LossReason.Visible = NeedLossReason;
    If Not NeedLossReason Then
        Object.LossReason = PredefinedValue("Enum.LostReason.EmptyRef");
    EndIf;
EndProcedure

