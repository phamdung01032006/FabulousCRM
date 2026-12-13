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
